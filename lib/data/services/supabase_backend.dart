import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'remote_sync_service.dart';
import 'supabase_auth_service.dart';
import 'supabase_sync_service.dart';

/// The connection to our Supabase project, and the services built on it.
///
/// `lib/data/services/` is the only folder that imports the Supabase SDK:
/// `main.dart` connects through [connect] and hands the services to the
/// repositories.
class SupabaseBackend {
  SupabaseBackend._(this._client);

  /// Connects to the project at [url] with its publishable key. Restores
  /// the session saved on the device, if any.
  static Future<SupabaseBackend> connect({
    required String url,
    required String publishableKey,
  }) async {
    await Supabase.initialize(url: url, publishableKey: publishableKey);
    return SupabaseBackend._(Supabase.instance.client);
  }

  final SupabaseClient _client;

  late final AuthService auth = SupabaseAuthService(_client.auth);
  late final RemoteSyncService sync = SupabaseSyncService(_client);
}
