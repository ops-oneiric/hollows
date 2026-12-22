extends Node
## The App Store: one non-consumable purchase, the full game.
##
## On iPhone this talks to StoreKit 2 through the GodotApplePlugins StoreKit
## extension (built into addons/ on a Mac by tools/build_apple.sh; not
## kept in the repository). Where that extension is missing (Linux, the tests,
## the editor) the store is "simulated": a purchase succeeds at once, so every
## screen can still be walked through. A release build without StoreKit sells
## nothing.

## The full-game unlock, as set up in App Store Connect.
const UNLOCK_ID := "com.helix.drillbot.unlock"
## Shown until StoreKit says otherwise.
const FALLBACK_PRICE := "$4.99"

## The full game is owned. `asked` is true when the player just bought or
## restored it, false when the App Store says so by itself (at start-up, from
## another device, Ask to Buy).
signal unlocked(asked: bool)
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
## How the last product request ended: "" (no answer yet), "missing" (the
## App Store answered without the unlock) or "failed" (it gave an error).
var _answer := ""
## A product request is out.
var _asking := false
## A restore is waiting on the entitlement check to say how it went, and what
## Apple said if it could not finish.
var _restore_pending := false
var _restore_trouble := ""
## Entitlement checks not answered yet.
var _checks := 0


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
		check()
		refresh()
	elif not OS.has_feature("template_release"):
		mode = "simulated"
		for_sale = true
	_log("store mode: %s" % mode)


## Asks the App Store for the unlock again, if it is not known yet.
func refresh() -> void:
	if mode != "storekit" or _product != null or _asking:
		return
	_asking = true
	_log("requesting product %s" % UNLOCK_ID)
	_kit.call("request_products", PackedStringArray([UNLOCK_ID]))


## Asks which purchases this Apple Account owns. Done at start-up, on coming
## back to the app and on opening the unlock card, so nobody is asked to pay
## for what they have.
func check() -> void:
	if mode != "storekit":
		return
	_checks += 1
	_kit.call("fetch_current_entitlements")


## Debug builds keep a log of what the App Store says, in the app's data
## folder (store_log.txt), to read off a test phone.
func _log(text: String) -> void:
	if not OS.is_debug_build():
		return
	var f := FileAccess.open("user://store_log.txt", FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open("user://store_log.txt", FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line("%s  %s" % [Time.get_datetime_string_from_system(), text])


## Whether a Buy button can do anything.
func can_buy() -> bool:
	return not busy and (mode == "simulated" or (mode == "storekit" and _product != null))


func buy() -> void:
	if not can_buy():
		if mode == "storekit" and _product == null:
			said.emit(_why_not_for_sale(), false)
			refresh()
		return
	if mode == "simulated":
		unlocked.emit(true)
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

func _why_not_for_sale() -> String:
	match _answer:
		"missing":
			var text := "The App Store does not offer the full game yet. Try again later."
			if OS.is_debug_build():
				text += " (No product %s for this app's bundle ID.)" % UNLOCK_ID
			return text
		"failed":
			return "Could not reach the App Store. Check the connection and try again."
	return "Still asking the App Store. Try again in a moment."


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
	_asking = false
	var ids: Array[String] = []
	for p: Object in products:
		if p != null:
			ids.append(String(_prop(p, ["product_id", "productId", "id"])))
	_log("products answer: status %d, %d product(s) %s" % [status, products.size(), ids])
	for p: Object in products:
		if p != null and String(_prop(p, ["product_id", "productId", "id"])) == UNLOCK_ID:
			_product = p
			var shown := String(_prop(p, ["display_price", "displayPrice"]))
			if shown != "":
				price = shown
			for_sale = true
	if _product == null:
		_answer = "missing" if status == 0 else "failed"
	else:
		_answer = ""
	changed.emit()


func _on_purchase(t: Object, status: int, message: String) -> void:
	_log("purchase answer: status %d, %s" % [status, message])
	busy = false
	changed.emit()
	if status == 0 and _is_unlock(t):
		# The game saves the unlock before Apple is told it was delivered.
		unlocked.emit(true)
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
		unlocked.emit(false)
	if t != null:
		t.call("finish")


func _on_entitlements(entitlements: Array) -> void:
	_log("entitlements: %d" % entitlements.size())
	var owned := false
	for t: Object in entitlements:
		if _is_unlock(t):
			owned = true
	_checks = maxi(0, _checks - 1)
	if owned:
		unlocked.emit(_restore_pending)
	if _restore_pending and (owned or _checks == 0):
		_restore_pending = false
		if owned:
			said.emit("Full game restored.", true)
		elif _restore_trouble != "":
			said.emit(_restore_trouble, false)
		else:
			said.emit("No full-game purchase on this Apple Account.", false)


func _on_restore(status: int, message: String) -> void:
	_log("restore answer: status %d, %s" % [status, message])
	busy = false
	changed.emit()
	# A finished sync refreshes the entitlements, which unlock if owned. Even
	# with no connection the phone may already know of the purchase.
	_restore_trouble = ""
	if status != 0:
		_restore_trouble = message if message != "" else "Restore did not finish."
	_restore_pending = true
	check()
