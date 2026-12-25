
/* Added by tools/tidy_export.sh from tools/fold_hook.cpp.
 *
 * Lets the game turn its screen on a folding iPhone. The app's settings list
 * only the upright position, so that every phone opens it upright, even one
 * held sideways. iOS lets an app's delegate answer for them once it runs, and
 * Godot's has no answer, so this adds one: any way up but upside down. What
 * then counts is what the game asks for: upright on every device, until
 * game.gd's _allow_turning asks for more on a phone that folds. */
#include <objc/runtime.h>

static unsigned long drillbot_orientations(id, SEL, id, id) {
	return (1UL << 1) | (1UL << 3) | (1UL << 4);
}

__attribute__((constructor)) static void drillbot_let_it_turn() {
	SEL ask = sel_registerName("application:supportedInterfaceOrientationsForWindow:");
	const char *names[] = { "GDTAppDelegate", "GDTAppDelegateIOS" };
	for (const char *name : names) {
		if (Class delegate = objc_getClass(name)) {
			class_addMethod(delegate, ask, (IMP)drillbot_orientations, "Q@:@@");
		}
	}
}
