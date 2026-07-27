/// NPC mobile primitives for Flutter.
///
/// Provides FFI bindings to the Rust `npcrs` core, a generic NPC service,
/// jinx execution, speech/TTS/timer services, local SQLite helpers, mobile
/// OS primitives, and reusable mobile UI widgets for NPC chat and voice input.
library;

export 'src/npc/npcrs_bindings.dart';
export 'src/npc/npc_service.dart';
export 'src/npc/jinx_models.dart';
export 'src/npc/jinx_parser.dart';
export 'src/npc/jinx_executor.dart';
export 'src/npc/agent_npc_chat_service.dart';

export 'src/db/database_service.dart';

export 'src/voice/speech_service.dart';
export 'src/voice/tts_service.dart';
export 'src/voice/timer_service.dart';

export 'src/os/app_launcher.dart';
export 'src/os/phone_service.dart';
export 'src/os/camera_service.dart';
export 'src/os/maps_service.dart';
export 'src/os/settings_service.dart';
export 'src/os/notification_service.dart';
export 'src/os/usage_guard.dart';

export 'src/ui/chat_page.dart';
export 'src/ui/voice_input_fab.dart';
