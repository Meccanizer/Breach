#include "register_types.h"

#include "breakable_panel.h"
#include "game_world.h"
#include "rules.h"
#include "voice_codec.h"

#include <gdextension_interface.h>
#include <godot_cpp/godot.hpp>

using namespace godot;

void initialize_core(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
        GDREGISTER_CLASS(BreakablePanel);
        GDREGISTER_CLASS(GameWorld);
        GDREGISTER_CLASS(Vitals);
        GDREGISTER_CLASS(MatchRules);
        GDREGISTER_CLASS(VoiceCodec);
    }
}

void uninitialize_core(ModuleInitializationLevel) {}

extern "C" GDExtensionBool GDE_EXPORT core_init(GDExtensionInterfaceGetProcAddress get_proc_address,
        GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
    GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
    init.register_initializer(initialize_core);
    init.register_terminator(uninitialize_core);
    init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
