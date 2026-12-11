// Copyright (c) 2026. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// The layout of the generated code: line breaks and indentation, written by
/// the generator itself instead of a formatter.
///
/// The emitter writes each declaration as one line: the reflection data of a
/// program is one expression of nested constructor calls, lists and maps. This
/// pass breaks every bracket group that does not fit on its line:
///
/// - a call or a map puts each argument or entry on its own line;
/// - a list of plain atoms (indices, flags, names) is filled up to the width;
/// - any other list puts each element on its own line;
/// - a call whose only argument is a list or map hugs it: `f([` ... `])`;
/// - a short group of plain atoms (`(low, high)`) is never broken;
/// - the elements are indented two spaces deeper than the line the group
///   starts on.
///
/// Only whitespace between tokens is added: string literals (raw, triple
/// quoted, with interpolations) and comments are copied as they are, and Dart
/// has no line-ending rules, so the code means what it meant. A group whose
/// source already spans lines keeps its own whitespace and only its contents
/// are laid out. The pass is linear in the size of the code and deterministic,
/// and laying out its own output changes nothing.
library;

/// The line width the layout keeps to. A line is longer only when an atom
/// (a string literal, a name) is longer by itself, or when it ends in a short
/// group of plain atoms ([_shortGroup]), which is never broken.
const int layoutWidth = 80;

/// A group of plain atoms no longer than this stays on one line.
const int _shortGroup = 40;

/// [code] laid out as the library documentation describes.
String layoutGeneratedCode(String code) {
  final nodes = _Parser(code).parseTopLevel();
  final writer = _Writer(code);
  writer.writeSequence(nodes, 0);
  return writer.toString();
}

/// A bracket group: `open` elements separated by commas `close`. Its elements
/// are sequences of nodes: a [String] (text copied as it is: names, literals,
/// operators, whitespace) or a nested [_Group].
class _Group {
  _Group(this.start, this.open);

  /// Where the group's open bracket is in the source.
  final int start;
  final String open;

  /// Just past the close bracket; the source's end when it is never closed.
  int end = 0;
  String close = '';
  final List<List<Object>> elements = [<Object>[]];

  /// Whether the group's source spans lines (a newline anywhere in it).
  bool hasNewline = false;
}

const _closerOf = {'(': ')', '[': ']', '{': '}'};

bool _isIdentifier(int c) =>
    (c >= 0x30 && c <= 0x39) || // 0-9
    (c >= 0x41 && c <= 0x5A) || // A-Z
    (c >= 0x61 && c <= 0x7A) || // a-z
    c == 0x5F || // _
    c == 0x24; // $

class _Parser {
  _Parser(this.code);

  final String code;
  int pos = 0;

  List<Object> parseTopLevel() {
    final nodes = <Object>[];
    _parseInto(nodes, null);
    return nodes;
  }

  /// Parses into [nodes] until the close bracket of [group] (null: the end).
  void _parseInto(List<Object> nodes, _Group? group) {
    var textStart = pos;
    var current = nodes;
    void flush() {
      if (pos > textStart) current.add(code.substring(textStart, pos));
    }

    while (pos < code.length) {
      final c = code[pos];
      if (c == "'" || c == '"') {
        pos = _stringEnd(pos, raw: false);
      } else if (c == 'r' &&
          pos + 1 < code.length &&
          (code[pos + 1] == "'" || code[pos + 1] == '"') &&
          (pos == 0 || !_isIdentifier(code.codeUnitAt(pos - 1)))) {
        pos = _stringEnd(pos + 1, raw: true);
      } else if (code.startsWith('//', pos)) {
        final newline = code.indexOf('\n', pos);
        pos = newline < 0 ? code.length : newline;
      } else if (code.startsWith('/*', pos)) {
        final close = code.indexOf('*/', pos + 2);
        pos = close < 0 ? code.length : close + 2;
        if (group != null) group.hasNewline = true; // keep a comment's place
      } else if (c == '<') {
        pos = _typeArgumentsEnd(pos) ?? pos + 1;
      } else if (c == '(' || c == '[' || c == '{') {
        flush();
        final child = _Group(pos, c);
        pos++;
        _parseInto(child.elements.first, child);
        current.add(child);
        if (group != null && child.hasNewline) group.hasNewline = true;
        textStart = pos;
        continue;
      } else if (group != null && c == _closerOf[group.open]) {
        flush();
        pos++;
        group
          ..close = c
          ..end = pos;
        return;
      } else if (group != null && c == ',') {
        flush();
        current = <Object>[];
        group.elements.add(current);
        pos++;
        textStart = pos;
        continue;
      } else {
        if (c == '\n' && group != null) group.hasNewline = true;
        pos++;
      }
    }
    flush();
    if (group != null) {
      // Never closed (not expected of generated code): keep it as written.
      group
        ..end = pos
        ..hasNewline = true;
    }
  }

  /// Just past the string literal whose opening quote is at [quote].
  int _stringEnd(int quote, {required bool raw}) {
    final q = code[quote];
    final triple = code.startsWith('$q$q$q', quote);
    final delimiter = triple ? '$q$q$q' : q;
    var i = quote + delimiter.length;
    while (i < code.length) {
      if (code.startsWith(delimiter, i)) return i + delimiter.length;
      final c = code[i];
      if (!raw && c == r'\') {
        i += 2;
      } else if (!raw && code.startsWith(r'${', i)) {
        i = _interpolationEnd(i + 2);
      } else {
        i++;
      }
    }
    return code.length;
  }

  /// Just past the `}` closing an interpolation whose expression starts at [i].
  int _interpolationEnd(int i) {
    var depth = 1;
    while (i < code.length) {
      final c = code[i];
      if (c == "'" || c == '"') {
        i = _stringEnd(i, raw: false);
        continue;
      }
      if (c == '{') depth++;
      if (c == '}' && --depth == 0) return i + 1;
      i++;
    }
    return code.length;
  }

  /// Just past the type arguments starting at the `<` at [start], when they
  /// are type arguments: names, dots, commas, `?` and nested `<>`, followed
  /// by a bracket (`<int>[`, `<K, V>{`, `f<T>(`). Null for a less-than.
  int? _typeArgumentsEnd(int start) {
    var depth = 0;
    for (var i = start; i < code.length; i++) {
      final c = code.codeUnitAt(i);
      if (c == 0x3C) {
        depth++;
      } else if (c == 0x3E) {
        if (--depth == 0) {
          if (i + 1 < code.length && '([{'.contains(code[i + 1])) {
            return i + 1;
          }
          return null;
        }
      } else if (!(_isIdentifier(c) ||
          c == 0x2E || // .
          c == 0x2C || // ,
          c == 0x20 || // space
          c == 0x3F)) {
        // ?
        return null;
      }
    }
    return null;
  }
}

class _Writer {
  _Writer(this.code);

  final String code;
  final StringBuffer _out = StringBuffer();

  /// The column the next character is written at.
  int _column = 0;

  /// The indentation of the line being written.
  int _lineIndent = 0;

  @override
  String toString() => _out.toString();

  void _write(String text) {
    _out.write(text);
    final newline = text.lastIndexOf('\n');
    if (newline < 0) {
      if (_column == _lineIndent && text.trim().isEmpty) {
        _lineIndent += text.length;
      }
      _column += text.length;
      return;
    }
    final rest = text.substring(newline + 1);
    _column = rest.length;
    _lineIndent = rest.length - rest.trimLeft().length;
  }

  void _newline(int indent) {
    _out
      ..write('\n')
      ..write(' ' * indent);
    _column = indent;
    _lineIndent = indent;
  }

  /// Writes [nodes] as they stand, laying out the groups among them;
  /// [suffix] is the width of the text that must follow them on their line.
  void writeSequence(List<Object> nodes, int suffix) {
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      if (node is String) {
        _write(node);
      } else {
        _writeGroup(
          node as _Group,
          i + 1 < nodes.length ? _lineLength(nodes[i + 1]) : suffix,
        );
      }
    }
  }

  /// The width [node] takes on the current line: up to its first newline.
  int _lineLength(Object node) {
    final text = node is String ? node : _flat(node as _Group);
    final newline = text.indexOf('\n');
    return newline < 0 ? text.length : newline;
  }

  String _flat(_Group group) => code.substring(group.start, group.end);

  void _writeGroup(_Group group, int suffix) {
    if (group.hasNewline) {
      // Laid out already (or holding a comment): keep its own whitespace and
      // lay out its contents.
      _write(group.open);
      for (var i = 0; i < group.elements.length; i++) {
        if (i > 0) _write(',');
        writeSequence(group.elements[i], 0);
      }
      _write(group.close);
      return;
    }
    final flat = _flat(group);
    if (_column + flat.length + suffix <= layoutWidth) {
      _write(flat);
      return;
    }

    final elements = [for (final e in group.elements) _trimmed(e)];
    var trailingComma = false;
    if (elements.length > 1 && elements.last.isEmpty) {
      elements.removeLast();
      trailingComma = true;
    }
    if (elements.length == 1 && elements.first.isEmpty ||
        flat.length <= _shortGroup && elements.every(_isAtom)) {
      // Empty, or a few plain arguments (`(low, high)`): breaking it would
      // spread a small call over lines to save a few columns.
      _write(flat);
      return;
    }

    final baseIndent = _lineIndent;
    if (group.open == '(' && elements.length == 1 && _hugs(elements.first)) {
      _write('(');
      writeSequence(elements.first, suffix + 1);
      _write(trailingComma ? ',)' : ')');
      return;
    }

    _write(group.open);
    final indent = baseIndent + 2;
    if (group.open == '[' && elements.every(_isAtom)) {
      _fill(elements, indent, trailingComma);
    } else {
      for (var i = 0; i < elements.length; i++) {
        _newline(indent);
        final last = i == elements.length - 1;
        writeSequence(elements[i], last && !trailingComma ? 0 : 1);
        if (!last || trailingComma) _write(',');
      }
    }
    _newline(baseIndent);
    _write(group.close);
  }

  /// [elements], each a single atom, filled into lines at [indent].
  void _fill(List<List<Object>> elements, int indent, bool trailingComma) {
    _newline(indent);
    for (var i = 0; i < elements.length; i++) {
      final text = elements[i].join();
      final last = i == elements.length - 1;
      final width = text.length + (last && !trailingComma ? 0 : 1);
      if (i > 0) {
        if (_column + 1 + width <= layoutWidth) {
          _write(' ');
        } else {
          _newline(indent);
        }
      }
      _write(text);
      if (!last || trailingComma) _write(',');
    }
  }

  /// A list or map, possibly with type arguments: hugged by a sole-argument
  /// call's parentheses.
  bool _hugs(List<Object> element) {
    final last = element.last;
    if (last is! _Group || last.open == '(') return false;
    if (element.length == 1) return true;
    return element.length == 2 &&
        _collectionPrefix.hasMatch(element.first as String);
  }

  /// What may stand before a hugged list or map: `const`, type arguments.
  static final _collectionPrefix = RegExp(r'^(const\s*)?(<.*>)?$');

  static bool _isAtom(List<Object> element) =>
      element.every((node) => node is String);

  /// [element] without the whitespace around it.
  static List<Object> _trimmed(List<Object> element) {
    final nodes = [...element];
    while (nodes.isNotEmpty && nodes.first is String) {
      final text = (nodes.first as String).trimLeft();
      if (text.isEmpty) {
        nodes.removeAt(0);
      } else {
        nodes[0] = text;
        break;
      }
    }
    while (nodes.isNotEmpty && nodes.last is String) {
      final text = (nodes.last as String).trimRight();
      if (text.isEmpty) {
        nodes.removeLast();
      } else {
        nodes[nodes.length - 1] = text;
        break;
      }
    }
    return nodes;
  }
}
