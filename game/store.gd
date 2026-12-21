extends Node
## The App Store: one non-consumable purchase, the full game.
##
## On iPhone this talks to StoreKit 2 through the GodotApplePlugins StoreKit
## extension (fetched into addons/ by tools/fetch_apple_plugins.sh; not kept
## in the repository). Where that extension is missing (the editor on Linux,
## the tests) the store is "simulated": a purchase succeeds at once, so every
## screen can still be walked through. A release build without StoreKit sells
## nothing.

## The full-game unlock, as set up in App Store Connect.
const UNLOCK_ID := "com.helix.drillbot.unlock"
## Shown until StoreKit says otherwise.
const FALLBACK_PRICE := "$4.99"

## The full game is owned (a purchase, a restore, or an entitlement found at
## start-up).
signal unlocked
## Something to tell the player: a cancelled, pending or failed purchase, or
## the outcome of a restore. `ok` is false for a failure.
signal said(text: String, ok: bool)
## The price or availability changed.
signal changed

## "storekit", "simulated" or "none".
var mode := "none"
## The localized price once StoreKit has the product, e.g. "$4.99".
var price := FALLBACK_PRICE
## A purchase or restore is in flight.
var busy := false
## StoreKit answered the product request and the unlock is for sale.
var for_sale := false

var _kit: Object = null
var _product: Object = null
## A restore is waiting on the entitlement check to say how it went.
var _restore_pending := false


func _ready() -> void:
	if ClassDB.class_exists("StoreKitManager"):
		mode = "storekit"
		_kit = ClassDB.instantiate("StoreKitManager")
		_kit.connect("products_request_completed", _on_products)
		_kit.connect("purchase_completed", _on_purchase)
		_kit.connect("transaction_updated", _on_transaction)
		_kit.connect("current_entitlements_fetch_completed", _on_entitlements)
		_kit.connect("restore_completed", _on_restore)
		_kit.call("start")
		_kit.call("fetch_current_entitlements")
		_kit.call("request_products", PackedStringArray([UNLOCK_ID]))
	elif not OS.has_feature("template_release"):
		mode = "simulated"
		for_sale = true


## Whether a Buy button can do anything.
func can_buy() -> bool:
	return not busy and (mode == "simulated" or (mode == "storekit" and _product != null))


func buy() -> void:
	if not can_buy():
		if mode == "storekit" and _product == null:
			said.emit("The App Store is not answering. Try again in a moment.", false)
			_kit.call("request_products", PackedStringArray([UNLOCK_ID]))
		return
	if mode == "simulated":
		unlocked.emit()
		said.emit("Full game unlocked (simulated store).", true)
		return
	busy = true
	changed.emit()
	_kit.call("purchase", _product)


func restore() -> void:
	if busy:
		return
	if mode == "simulated":
		said.emit("Nothing to restore (simulated store).", true)
		return
	if mode != "storekit":
		said.emit("Purchases cannot be restored on this device.", false)
		return
	busy = true
	changed.emit()
	_kit.call("restore_purchases")


# ------------------------------------------------------------------ storekit

## Reads a property the extension may name in snake or camel case.
static func _prop(o: Object, names: Array[String]) -> Variant:
	for n in names:
		var v: Variant = o.get(n)
		if v != null:
			return v
	return null


func _is_unlock(t: Object) -> bool:
	if t == null:
		return false
	var id := String(_prop(t, ["product_id", "productID", "productId"]))
	var revoked: Variant = _prop(t, ["revocation_date", "revocationDate"])
	return id == UNLOCK_ID and (revoked == null or float(revoked) <= 0.0)


func _on_products(products: Array, status: int) -> void:
	for p: Object in products:
		if p != null and String(_prop(p, ["product_id", "productId", "id"])) == UNLOCK_ID:
			_product = p
			var shown := String(_prop(p, ["display_price", "displayPrice"]))
			if shown != "":
				price = shown
			for_sale = true
	changed.emit()


func _on_purchase(t: Object, status: int, message: String) -> void:
	busy = false
	changed.emit()
	if status == 0 and _is_unlock(t):
		unlocked.emit()
		t.call("finish")
		said.emit("Full game unlocked. Thank you!", true)
		return
	match status:
		4:  # The player closed the sheet.
			pass
		5:
			said.emit("Waiting for approval. The game unlocks when it comes through.", true)
		_:
			said.emit(message if message != "" else "The purchase did not go through.", false)


## Purchases made elsewhere (another device, Ask to Buy, a refund reversed)
## and ones left unfinished last time.
func _on_transaction(t: Object) -> void:
	if _is_unlock(t):
		unlocked.emit()
	if t != null:
		t.call("finish")


func _on_entitlements(entitlements: Array) -> void:
	var owned := false
	for t: Object in entitlements:
		if _is_unlock(t):
			owned = true
	if owned:
		unlocked.emit()
	if _restore_pending:
		_restore_pending = false
		if owned:
			said.emit("Full game restored.", true)
		else:
			said.emit("No full-game purchase on this Apple Account.", false)


func _on_restore(status: int, message: String) -> void:
	busy = false
	changed.emit()
	if status != 0:
		said.emit(message if message != "" else "Restore did not finish.", false)
		return
	# A finished sync refreshes the entitlements, which unlock if owned.
	_restore_pending = true
	_kit.call("fetch_current_entitlements")
