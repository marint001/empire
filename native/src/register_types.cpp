// Tells Godot which classes this library brings.
#include "earth_land.h"
#include "map_tables.h"
#include "route_search.h"
#include "unit_data.h"
#include "unit_painter.h"
#include "unit_rating.h"
#include "war_field.h"

#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

static void initialize(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(empire::EarthLand);
		GDREGISTER_CLASS(empire::MapTables);
		GDREGISTER_CLASS(empire::RouteSearch);
		GDREGISTER_CLASS(empire::UnitData);
		GDREGISTER_CLASS(empire::WarField);
		GDREGISTER_CLASS(empire::UnitRating);
		GDREGISTER_CLASS(empire::UnitPainter);
	}
}

static void terminate(ModuleInitializationLevel level) {}

extern "C" GDExtensionBool GDE_EXPORT empire_native_init(GDExtensionInterfaceGetProcAddress get_proc_address,
		const GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
	GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
	init.register_initializer(initialize);
	init.register_terminator(terminate);
	init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
