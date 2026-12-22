extends RefCounted
## Stands in for Apple's StoreKit classes in the tests: the part of
## StoreKitManager the store calls, and transactions to hand it.

var checks := 0
var bought := 0


func fetch_current_entitlements() -> void:
	checks += 1


func request_products(_ids: PackedStringArray) -> void:
	pass


func purchase(_product: Object) -> void:
	bought += 1


func restore_purchases() -> void:
	pass


class Transaction extends RefCounted:
	var productID := "com.helix.drillbot.unlock"
	var revocationDate := 0.0
	var finished := 0
	## Called when the store says it has delivered this.
	var on_finish := Callable()

	func finish() -> void:
		finished += 1
		if on_finish.is_valid():
			on_finish.call()
