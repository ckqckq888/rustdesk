// Sunlogin-style on-screen game pad overlay for the Android remote session.
//   - bottom row: 9 user-configurable keys / combos / mouse buttons
//   - left: virtual joystick sending relative mouse movement (no WASD keys)
//   - right: mutually exclusive 左键 / 右键 selector; when one is lit, tapping the
//     remote screen sends that mouse button down/up
//   - tap the round gamepad button (top-right) to show/hide; long-press it to
//     edit; long-press any bottom key to change its content
//
// Layout is stored in local option `custom-keys-overlay`.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

const String _kCustomKeysOption = 'custom-keys-overlay';
const int _kSlotCount = 9;

const List<String> _kDefaultSlots = <String>[
  'VK_1',
  'VK_2',
  'VK_Q',
  'VK_W',
  'VK_E',
  'VK_R',
  'VK_T',
  'VK_ESCAPE',
  'VK_SPACE',
];

const List<List<String>> _kKeyChoices = <List<String>>[
  <String>['1', 'VK_1'],
  <String>['2', 'VK_2'],
  <String>['3', 'VK_3'],
  <String>['4', 'VK_4'],
  <String>['5', 'VK_5'],
  <String>['6', 'VK_6'],
  <String>['7', 'VK_7'],
  <String>['8', 'VK_8'],
  <String>['9', 'VK_9'],
  <String>['0', 'VK_0'],
  <String>['Q', 'VK_Q'],
  <String>['W', 'VK_W'],
  <String>['E', 'VK_E'],
  <String>['R', 'VK_R'],
  <String>['T', 'VK_T'],
  <String>['A', 'VK_A'],
  <String>['S', 'VK_S'],
  <String>['D', 'VK_D'],
  <String>['F', 'VK_F'],
  <String>['G', 'VK_G'],
  <String>['Z', 'VK_Z'],
  <String>['X', 'VK_X'],
  <String>['C', 'VK_C'],
  <String>['V', 'VK_V'],
  <String>['I', 'VK_I'],
  <String>['Space', 'VK_SPACE'],
  <String>['Esc', 'VK_ESCAPE'],
  <String>['Enter', 'VK_ENTER'],
  <String>['Tab', 'VK_TAB'],
  <String>['Shift', 'VK_SHIFT'],
  <String>['Ctrl', 'VK_CONTROL'],
  <String>['Alt', 'VK_MENU'],
  <String>['↑', 'VK_UP'],
  <String>['↓', 'VK_DOWN'],
  <String>['←', 'VK_LEFT'],
  <String>['→', 'VK_RIGHT'],
  <String>['F1', 'VK_F1'],
  <String>['F2', 'VK_F2'],
  <String>['F3', 'VK_F3'],
  <String>['F4', 'VK_F4'],
  <String>['左键', 'MOUSE_LEFT'],
  <String>['右键', 'MOUSE_RIGHT'],
  <String>['中键', 'MOUSE_MIDDLE'],
];

double _clampD(double v, double lo, double hi) {
  if (hi < lo) return lo;
  if (v < lo) return lo;
  if (v > hi) return hi;
  return v;
}

String _prettyName(String spec) {
  if (spec == 'MOUSE_LEFT') return '左键';
  if (spec == 'MOUSE_RIGHT') return '右键';
  if (spec == 'MOUSE_MIDDLE') return '中键';
  return spec
      .split('+')
      .where((e) => e.isNotEmpty)
      .map((p) => p
          .replaceAll('VK_CONTROL', 'Ctrl')
          .replaceAll('VK_SHIFT', 'Shift')
          .replaceAll('VK_MENU', 'Alt')
          .replaceAll('VK_SPACE', 'Space')
          .replaceAll('VK_ESCAPE', 'Esc')
          .replaceAll('VK_ENTER', 'Enter')
          .replaceAll('VK_BACK', 'Back')
          .replaceAll('VK_TAB', 'Tab')
          .replaceAll('VK_UP', '↑')
          .replaceAll('VK_DOWN', '↓')
          .replaceAll('VK_LEFT', '←')
          .replaceAll('VK_RIGHT', '→')
          .replaceAll('VK_', ''))
      .join('+');
}

class CustomKeysOverlay extends StatefulWidget {
  final InputModel inputModel;

  const CustomKeysOverlay({super.key, required this.inputModel});

  @override
  State<CustomKeysOverlay> createState() => _CustomKeysOverlayState();
}

class _CustomKeysOverlayState extends State<CustomKeysOverlay> {
  bool _loaded = false;
  bool _visible = false;
  bool _editing = false;
  double _sensitivity = 2.0;
  String? _mouseButton = 'left'; // 'left' | 'right' | null
  List<String> _slots = List<String>.from(_kDefaultSlots);
  List<String> _labels = List<String>.filled(_kSlotCount, '');

  final Map<int, String> _pressedSlots = <int, String>{};
  final Map<int, String> _pointerButtons = <int, String>{};
  final Map<int, Offset> _pointerPos = <int, Offset>{};
  Timer? _slotLongPressTimer;
  Offset _joyKnob = Offset.zero;
  Offset? _joyLast;
  Offset? _virtualCursor;
  Size _screenSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _slotLongPressTimer?.cancel();
    _releaseAll(rebuild: false);
    super.dispose();
  }

  void _load() {
    try {
      final raw = bind.mainGetLocalOption(key: _kCustomKeysOption);
      if (raw.isNotEmpty) {
        final data = jsonDecode(raw);
        if (data is Map) {
          _visible = data['visible'] == true;
          final s = data['sensitivity'];
          if (s is num) _sensitivity = _clampD(s.toDouble(), 0.5, 6.0);
          final mb = data['mouseButton'];
          if (mb == 'left' || mb == 'right') _mouseButton = mb;
          if (mb == 'off') _mouseButton = null;
          final slots = data['slots'];
          if (slots is List) {
            final list = List<String>.filled(_kSlotCount, '');
            for (var i = 0; i < _kSlotCount && i < slots.length; i++) {
              final v = slots[i];
              if (v is String) list[i] = v;
            }
            _slots = list;
          }
          final labels = data['labels'];
          if (labels is List) {
            final list = List<String>.filled(_kSlotCount, '');
            for (var i = 0; i < _kSlotCount && i < labels.length; i++) {
              final v = labels[i];
              if (v is String) list[i] = v;
            }
            _labels = list;
          }
        }
      }
    } catch (_) {}
    _loaded = true;
  }

  void _save() {
    try {
      bind.mainSetLocalOption(
        key: _kCustomKeysOption,
        value: jsonEncode(<String, dynamic>{
          'visible': _visible,
          'mouseButton': _mouseButton ?? 'off',
          'sensitivity': _sensitivity,
          'slots': _slots,
          'labels': _labels,
        }),
      );
    } catch (_) {}
  }

  String _labelFor(int i) {
    final custom = _labels[i];
    if (custom.isNotEmpty) return custom;
    return _prettyName(_slots[i]);
  }

  void _sendSpecDown(String spec) {
    final im = widget.inputModel;
    for (final p in spec.split('+')) {
      if (p.isEmpty) continue;
      if (p == 'MOUSE_LEFT') {
        im.tapDown(MouseButtons.left);
      } else if (p == 'MOUSE_RIGHT') {
        im.tapDown(MouseButtons.right);
      } else if (p == 'MOUSE_MIDDLE') {
        im.tapDown(MouseButtons.wheel);
      } else {
        if (p == 'VK_SHIFT') im.shift = true;
        if (p == 'VK_CONTROL') im.ctrl = true;
        if (p == 'VK_MENU') im.alt = true;
        im.inputKey(p, down: true, press: false);
      }
    }
  }

  void _sendSpecUp(String spec) {
    final im = widget.inputModel;
    for (final p in spec.split('+').reversed) {
      if (p.isEmpty) continue;
      if (p == 'MOUSE_LEFT') {
        im.tapUp(MouseButtons.left);
      } else if (p == 'MOUSE_RIGHT') {
        im.tapUp(MouseButtons.right);
      } else if (p == 'MOUSE_MIDDLE') {
        im.tapUp(MouseButtons.wheel);
      } else {
        im.inputKey(p, down: false, press: false);
        if (p == 'VK_SHIFT') im.shift = false;
        if (p == 'VK_CONTROL') im.ctrl = false;
        if (p == 'VK_MENU') im.alt = false;
      }
    }
  }

  void _slotDown(int i) {
    if (i < 0 || i >= _slots.length) return;
    if (_pressedSlots.containsKey(i)) return;
    final spec = _slots[i];
    if (spec.isEmpty) return;
    _pressedSlots[i] = spec;
    _sendSpecDown(spec);
    if (mounted) setState(() {});
  }

  void _slotUp(int i, {bool rebuild = true}) {
    final spec = _pressedSlots.remove(i);
    if (spec == null) return;
    _sendSpecUp(spec);
    if (rebuild && mounted) setState(() {});
  }

  void _releaseAll({bool rebuild = true}) {
    for (final i in _pressedSlots.keys.toList()) {
      _slotUp(i, rebuild: false);
    }
    if (_pointerButtons.isNotEmpty) {
      final btn = _pointerButtons.values.last;
      _pointerButtons.clear();
      _pointerPos.clear();
      if (btn == 'right') {
        widget.inputModel.tapUp(MouseButtons.right);
      } else if (btn == 'left') {
        widget.inputModel.tapUp(MouseButtons.left);
      }
    }
    _joyKnob = Offset.zero;
    _joyLast = null;
    if (rebuild && mounted) setState(() {});
  }

  void _ensureRelativeMouse() {
    final im = widget.inputModel;
    if (!im.isRelativeMouseModeSupported) return;
    if (!im.relativeMouseMode.value) {
      im.setRelativeMouseMode(true);
    }
  }

  void _moveVirtualCursor(double dx, double dy) {
    if (_screenSize == Size.zero) return;
    final cur = _virtualCursor ?? Offset(_screenSize.width / 2, _screenSize.height / 2);
    final x = _clampD(cur.dx + dx, 0.0, _screenSize.width - 24.0);
    final y = _clampD(cur.dy + dy, 0.0, _screenSize.height - 28.0);
    _virtualCursor = Offset(x, y);
  }

  void _joyUpdate(Offset local, double radius) {
    final center = Offset(radius, radius);
    var d = local - center;
    final maxLen = radius * 0.6;
    final len = d.distance;
    if (len > maxLen && len > 0) d = d / len * maxLen;
    final last = _joyLast ?? center;
    final dx = (local.dx - last.dx) * _sensitivity;
    final dy = (local.dy - last.dy) * _sensitivity;
    _joyLast = local;
    _ensureRelativeMouse();
    _moveVirtualCursor(dx, dy);
    unawaited(widget.inputModel.sendMobileRelativeMouseMove(dx, dy));
    if (mounted) {
      setState(() {
        _joyKnob = d;
      });
    }
  }

  void _joyReset() {
    _joyLast = null;
    if (mounted) {
      setState(() {
        _joyKnob = Offset.zero;
      });
    }
  }

  void _resetLayout() {
    _releaseAll(rebuild: false);
    setState(() {
      _slots = List<String>.from(_kDefaultSlots);
      _labels = List<String>.filled(_kSlotCount, '');
      _mouseButton = 'left';
      _sensitivity = 2.0;
    });
    _save();
  }

  void _showSlotDialog(int index) {
    if (index < 0 || index >= _slots.length) return;
    _releaseAll();
    String spec = _slots[index];
    final labelCtrl = TextEditingController(text: _labels[index]);
    final mods = <String>{};
    for (final p in spec.split('+')) {
      if (p == 'VK_CONTROL' || p == 'VK_SHIFT' || p == 'VK_MENU') {
        mods.add(p);
      }
    }

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx2, setDialogState) {
            Widget chip(String text, bool selected, VoidCallback onTap) {
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xCC1E88E5)
                        : const Color(0x33FFFFFF),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    text,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
              );
            }

            return AlertDialog(
              backgroundColor: const Color(0xF0222222),
              title: Text(
                '设置第 ${index + 1} 个按键',
                style: const TextStyle(color: Colors.white, fontSize: 16),
              ),
              content: SizedBox(
                width: 330,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        '显示文字（留空则按按键名显示）：',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      TextField(
                        controller: labelCtrl,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 14),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: '例如 Q / 1 / 技能名',
                          hintStyle:
                              TextStyle(color: Colors.white38, fontSize: 13),
                          enabledBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: Colors.white38),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: Color(0xFF1E88E5)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        '组合修饰键（可多选，再点下面的按键）：',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: <Widget>[
                          chip('Ctrl', mods.contains('VK_CONTROL'), () {
                            setDialogState(() {
                              if (!mods.add('VK_CONTROL')) {
                                mods.remove('VK_CONTROL');
                              }
                            });
                          }),
                          const SizedBox(width: 6),
                          chip('Shift', mods.contains('VK_SHIFT'), () {
                            setDialogState(() {
                              if (!mods.add('VK_SHIFT')) {
                                mods.remove('VK_SHIFT');
                              }
                            });
                          }),
                          const SizedBox(width: 6),
                          chip('Alt', mods.contains('VK_MENU'), () {
                            setDialogState(() {
                              if (!mods.add('VK_MENU')) {
                                mods.remove('VK_MENU');
                              }
                            });
                          }),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        '选择按键：',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _kKeyChoices.map<Widget>((c) {
                          final expected = c[1].startsWith('MOUSE_')
                              ? c[1]
                              : <String>[
                                    if (mods.contains('VK_CONTROL'))
                                      'VK_CONTROL',
                                    if (mods.contains('VK_SHIFT')) 'VK_SHIFT',
                                    if (mods.contains('VK_MENU')) 'VK_MENU',
                                  ].join('+') +
                                  (mods.isEmpty ? '' : '+') +
                                  c[1];
                          return chip(c[0], spec == expected, () {
                            setDialogState(() {
                              spec = expected;
                            });
                          });
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () {
                    setState(() {
                      _slots[index] = '';
                      _labels[index] = '';
                    });
                    _save();
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('清空此键',
                      style: TextStyle(color: Colors.redAccent)),
                ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('取消',
                      style: TextStyle(color: Colors.white70)),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _slots[index] = spec;
                      _labels[index] = labelCtrl.text.trim();
                    });
                    _save();
                    Navigator.of(ctx).pop();
                  },
                  child:
                      const Text('保存', style: TextStyle(color: Colors.white)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _barButton(String text, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0x33FFFFFF),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          text,
          style: const TextStyle(color: Colors.white, fontSize: 12),
        ),
      ),
    );
  }

  Widget _buildEditBar() {
    return Positioned(
      left: 56,
      right: 56,
      top: 8,
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xDD222222),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text(
                '点底部键设置',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(width: 6),
              _barButton('灵敏度:${_sensitivity.toStringAsFixed(1)}', () {
                setState(() {
                  _sensitivity = _sensitivity >= 5.0 ? 1.0 : _sensitivity + 1.0;
                });
                _save();
              }),
              const SizedBox(width: 4),
              _barButton('重置', _resetLayout),
              const SizedBox(width: 4),
              _barButton('完成', () {
                setState(() {
                  _editing = false;
                });
                _save();
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToggle() {
    return Positioned(
      right: 10,
      top: 10,
      child: Opacity(
        opacity: 0.85,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_editing) {
              setState(() {
                _editing = false;
              });
              _save();
              return;
            }
            _releaseAll(rebuild: false);
            setState(() {
              _visible = !_visible;
            });
            _save();
          },
          onLongPress: () {
            _releaseAll(rebuild: false);
            setState(() {
              _editing = !_editing;
              _visible = true;
            });
            _save();
          },
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: _editing
                  ? const Color(0xCCFF9800)
                  : const Color(0x99000000),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0x66FFFFFF), width: 1),
            ),
            child: Icon(
              _editing ? Icons.check : Icons.videogame_asset,
              color: Colors.white,
              size: 21,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVirtualCursor() {
    final cur = _virtualCursor ??
        Offset(_screenSize.width / 2, _screenSize.height / 2);
    return Positioned(
      left: cur.dx,
      top: cur.dy,
      child: IgnorePointer(
        child: CustomPaint(
          size: const Size(24, 28),
          painter: const _MouseArrowPainter(),
        ),
      ),
    );
  }

  Widget _buildScreenCatcher() {
    final mode = _mouseButton;
    if (mode == null) return const SizedBox.shrink();
    return Positioned.fill(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          final wasEmpty = _pointerButtons.isEmpty;
          _pointerButtons[e.pointer] = mode;
          _pointerPos[e.pointer] = e.localPosition;
          if (wasEmpty) {
            widget.inputModel.tapDown(
                mode == 'right' ? MouseButtons.right : MouseButtons.left);
          }
        },
        onPointerMove: (e) {
          final last = _pointerPos[e.pointer];
          if (last == null) return;
          _pointerPos[e.pointer] = e.localPosition;
          final dx = (e.localPosition.dx - last.dx) * _sensitivity;
          final dy = (e.localPosition.dy - last.dy) * _sensitivity;
          _ensureRelativeMouse();
          _moveVirtualCursor(dx, dy);
          unawaited(widget.inputModel.sendMobileRelativeMouseMove(dx, dy));
          if (mounted) setState(() {});
        },
        onPointerUp: (e) {
          final btn = _pointerButtons.remove(e.pointer);
          _pointerPos.remove(e.pointer);
          if (_pointerButtons.isEmpty && btn != null) {
            widget.inputModel.tapUp(btn == 'right'
                ? MouseButtons.right
                : MouseButtons.left);
          }
        },
        onPointerCancel: (e) {
          final btn = _pointerButtons.remove(e.pointer);
          _pointerPos.remove(e.pointer);
          if (_pointerButtons.isEmpty && btn != null) {
            widget.inputModel.tapUp(btn == 'right'
                ? MouseButtons.right
                : MouseButtons.left);
          }
        },
      ),
    );
  }

  Widget _buildJoystick(double size, double bottomAbove) {
    final r = size / 2;
    return Positioned(
      left: 12,
      bottom: bottomAbove,
      width: size,
      height: size,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (d) {
          _joyLast = d.localPosition;
          _ensureRelativeMouse();
        },
        onPanUpdate: (d) => _joyUpdate(d.localPosition, r),
        onPanEnd: (_) => _joyReset(),
        onPanCancel: () => _joyReset(),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0x44000000),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0x88FFFFFF), width: 1.2),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Transform.translate(
                offset: _joyKnob,
                child: Container(
                  width: size * 0.36,
                  height: size * 0.36,
                  decoration: BoxDecoration(
                    color: _joyKnob == Offset.zero
                        ? const Color(0x77FFFFFF)
                        : const Color(0xCC1E88E5),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mouseTile(String label, String value, double unit) {
    final active = _mouseButton == value;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() {
          _mouseButton = active ? null : value;
        });
        _save();
      },
      child: Container(
        width: unit * 1.35,
        height: unit * 0.8,
        decoration: BoxDecoration(
          color: active ? const Color(0xDD1E88E5) : const Color(0x88000000),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? Colors.white : const Color(0x66FFFFFF),
            width: active ? 2.0 : 1.0,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildMouseSelector(double unit, double bottomAbove) {
    return Positioned(
      right: 10,
      bottom: bottomAbove,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          _mouseTile('右键', 'right', unit),
          const SizedBox(height: 8),
          _mouseTile('左键', 'left', unit),
        ],
      ),
    );
  }

  Widget _buildBottomRow(double w, double unit) {
    const pad = 8.0;
    const gap = 4.0;
    final fontSize = _clampD(unit * 0.28, 10.0, 15.0);
    final row = Row(
      children: List<Widget>.generate(_kSlotCount, (i) {
        final spec = _slots[i];
        final isBlank = spec.isEmpty;
        final text = _labelFor(i);
        final pressed = _pressedSlots.containsKey(i);
        return Expanded(
          child: Listener(
            onPointerDown: (_) {
              if (_editing) return;
              _slotLongPressTimer?.cancel();
              _slotLongPressTimer = Timer(const Duration(milliseconds: 550), () {
                _slotLongPressTimer = null;
                _slotUp(i, rebuild: false);
                _showSlotDialog(i);
              });
              _slotDown(i);
            },
            onPointerUp: (_) {
              _slotLongPressTimer?.cancel();
              _slotLongPressTimer = null;
              _slotUp(i);
            },
            onPointerCancel: (_) {
              _slotLongPressTimer?.cancel();
              _slotLongPressTimer = null;
              _slotUp(i);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _editing ? () => _showSlotDialog(i) : null,
              child: Container(
                height: unit,
                margin: EdgeInsets.only(right: i == _kSlotCount - 1 ? 0 : gap),
                decoration: BoxDecoration(
                  color: pressed
                      ? const Color(0xCC1E88E5)
                      : (isBlank
                          ? const Color(0x22000000)
                          : const Color(0x88000000)),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _editing
                        ? const Color(0xFFFFC107)
                        : (isBlank
                            ? const Color(0x33FFFFFF)
                            : const Color(0x66FFFFFF)),
                    width: _editing ? 1.4 : 1.0,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isBlank ? Colors.white38 : Colors.white,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
    return Positioned(
      left: pad,
      right: pad,
      bottom: 8,
      child: row,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        if (w <= 0 || h <= 0) return const SizedBox.shrink();
        _screenSize = Size(w, h);
        final base = w < h ? w : h;
        final unit = (base * 0.145).clamp(48.0, 68.0).toDouble();
        final bottomAbove = unit + 18.0;
        final children = <Widget>[];
        if (_visible) {
          children.add(_buildScreenCatcher());
          final js = (base * 0.36).clamp(116.0, 160.0).toDouble();
          children.add(_buildJoystick(js, bottomAbove));
          children.add(_buildMouseSelector(unit, bottomAbove));
          children.add(_buildBottomRow(w, unit));
        }
        if (_editing) {
          children.add(_buildEditBar());
        }
        children.add(_buildVirtualCursor());
        children.add(_buildToggle());
        return Stack(children: children);
      },
    );
  }
}

class _MouseArrowPainter extends CustomPainter {
  const _MouseArrowPainter();

  static Path _arrowPath() {
    return Path()
      ..moveTo(1, 1)
      ..lineTo(1, 22)
      ..lineTo(6.5, 17)
      ..lineTo(10.5, 25)
      ..lineTo(13.5, 23.5)
      ..lineTo(9.5, 15.5)
      ..lineTo(17, 15.5)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _arrowPath();
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _MouseArrowPainter oldDelegate) => false;
}
