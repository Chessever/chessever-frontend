import 'package:realtime_client/realtime_client.dart';

/// No sockets or timers: drive the production repository's SDK callbacks.
class FakeWatchRealtime extends RealtimeClient {
  FakeWatchRealtime() : super('https://example.invalid/realtime/v1');
  late FakeWatchChannel subscription;
  int closed = 0;

  @override
  RealtimeChannel channel(
    String topic, [
    RealtimeChannelConfig config = const RealtimeChannelConfig(),
  ]) => subscription = FakeWatchChannel(topic, this);

  @override
  Future<String> removeChannel(RealtimeChannel channel) async => 'ok';

  @override
  Future<void> disconnect({int? code, String? reason}) async {
    closed++;
  }

  @override
  Future<List<String>> removeAllChannels() async {
    closed++;
    return [];
  }
}

class FakeWatchChannel extends RealtimeChannel {
  FakeWatchChannel(super.topic, super.socket);
  PostgresChangeFilter? filter;
  void Function(PostgresChangePayload)? receive;
  void Function(RealtimeSubscribeStatus, Object?)? status;
  String? schema;
  String? table;

  @override
  RealtimeChannel onPostgresChanges({
    required PostgresChangeEvent event,
    String? schema,
    String? table,
    PostgresChangeFilter? filter,
    List<PostgresChangeFilter>? filters,
    List<String>? select,
    required void Function(PostgresChangePayload) callback,
  }) {
    this.schema = schema;
    this.table = table;
    this.filter = filter;
    receive = callback;
    return this;
  }

  @override
  RealtimeChannel subscribe([
    void Function(RealtimeSubscribeStatus, Object?)? callback,
    Duration? timeout,
  ]) {
    status = callback;
    return this;
  }

  void join() => status?.call(RealtimeSubscribeStatus.subscribed, null);

  void emit(Map<String, dynamic> row) => receive?.call(
    PostgresChangePayload(
      schema: 'public',
      table: 'games',
      commitTimestamp: DateTime.utc(2026),
      eventType: PostgresChangeEvent.update,
      newRecord: row,
      oldRecord: const {},
      errors: null,
    ),
  );
}
