class SseEvent {
  const SseEvent({this.event, this.id, required this.data});

  final String? event;
  final String? id;
  final String data;
}

class SseParser {
  final StringBuffer _buffer = StringBuffer();
  final List<String> _dataLines = [];
  String? _eventName;
  String? _eventId;

  List<SseEvent> feed(String chunk) {
    if (chunk.isEmpty) return const [];
    _buffer.write(chunk);
    final text = _buffer.toString();
    final lines = text.split('\n');
    _buffer
      ..clear()
      ..write(lines.removeLast());
    return _consumeLines(lines);
  }

  List<SseEvent> flush() {
    final events = <SseEvent>[];
    final remaining = _buffer.toString();
    if (remaining.isNotEmpty) {
      _buffer.clear();
      final line = remaining.endsWith('\r')
          ? remaining.substring(0, remaining.length - 1)
          : remaining;
      final event = _consumeLine(line);
      if (event != null) events.add(event);
    }
    final finalEvent = _dispatch();
    if (finalEvent != null) events.add(finalEvent);
    return events;
  }

  List<SseEvent> _consumeLines(List<String> lines) {
    final events = <SseEvent>[];
    for (final rawLine in lines) {
      final line = rawLine.endsWith('\r')
          ? rawLine.substring(0, rawLine.length - 1)
          : rawLine;
      final event = _consumeLine(line);
      if (event != null) events.add(event);
    }
    return events;
  }

  SseEvent? _consumeLine(String line) {
    if (line.isEmpty) return _dispatch();
    if (line.startsWith(':')) return null;
    final separator = line.indexOf(':');
    final field = separator < 0 ? line : line.substring(0, separator);
    var value = separator < 0 ? '' : line.substring(separator + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    switch (field) {
      case 'data':
        _dataLines.add(value);
      case 'event':
        _eventName = value;
      case 'id':
        _eventId = value;
    }
    return null;
  }

  SseEvent? _dispatch() {
    if (_dataLines.isEmpty) {
      _eventName = null;
      _eventId = null;
      return null;
    }
    final event = SseEvent(
      event: _eventName,
      id: _eventId,
      data: _dataLines.join('\n'),
    );
    _dataLines.clear();
    _eventName = null;
    _eventId = null;
    return event;
  }
}