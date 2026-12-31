// Custom on-screen game pad overlay for the mobile (Android) remote session,
// modelled after Sunlogin's game keyboard:
//   - left bottom: a virtual WASD joystick (drag to move, supports diagonals)
//   - right side  : custom keys and mouse left / right / middle buttons
//   - any key can be a combo, e.g. Ctrl+C or Shift+W
//   - keys send real key-down on press and key-up on release, so holding a
//     button keeps the key held on the remote side; mouse buttons can be held
//     while another finger drags on the screen (multi-touch)
//   - long-press the floating round button to enter edit mode: drag keys,
//     delete them, add single / combo / mouse buttons, reset layout
//
// Layout is stored in the local config option `custom-keys-overlay`.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

const String _kCustomKeysOption = 'custom-keys-overlay';

double _clampD(double v, double lo, double hi) {
  if (hi < lo) return lo;
  if (v < lo) return lo;
  if (v > hi) return hi;
  return v;
}

double _clamp01(double v) => _clampD(v, 0.0, 1.0);

String _prettyName(String name) {
  return name
      .replaceAll('VK_CONTROL', 'Ctrl')
      .replaceAll('VK_SHIFT', 'Shift')
      .replaceAll('VK_MENU', 'Alt')
      .replaceAll('VK_SPACE', 'Space')
      .replaceAll('VK_ESCAPE', 'Esc')
      .replaceAll('VK_ENTER', 'Enter')
      .replaceAll('VK_BACK', 'Back')
      .replaceAll('VK_TAB', 'Tab')
      .replaceAll('VK_UP', 'Up')
      .replaceAll('VK_DOWN', 'Down')
      .replaceAll('VK_LEFT', 'Left')
      .replaceAll('VK_RIGHT', 'Right')
      .replaceAll('VK_', '');
}

class _KeyDef {
  String label;
  String spec; // e.g. "VK_W", "VK_CONTROL+VK_C", "MOUSE_LEFT"
  double x; // 0..1, center of the button relative to the overlay width
  double y; // 0..1, center of the button relative to the overlay height

  _KeyDef(this.label, this.spec, this.x, this.y);

  Map<String, dynamic> toJson() {
    return <String, dynamic>{'label': label, 'name': spec, 'x': x, 'y': y};
  }

  static _KeyDef? fromJson(dynamic v) {
    if (v is! Map) return null;
    final label = v['label'];
    final name = v['name'];
    final x = v['x'];
    final y = v['y'];
    if (label is! String || name is! String || x is! num || y is! num) {
      return null;
    }
    return _KeyDef(
        label, name, _clamp01(x.toDouble()), _clamp01(y.toDouble()));
  }
}

List<_KeyDef> _defaultKeys() {
  return <_KeyDef>[
    _KeyDef('Space', 'VK_SPACE', 0.58, 0.88),
    _KeyDef('Shift', 'VK_SHIFT', 0.86, 0.88),
    _KeyDef('Ctrl', 'VK_CONTROL', 0.62, 0.70),
    _KeyDef('E', 'VK_E', 0.78, 0.56),
    _KeyDef('左键', 'MOUSE_LEFT', 0.91, 0.72),
    _KeyDef('右键', 'MOUSE_RIGHT', 0.92, 0.46),
  ];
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
  bool _joystick = true;
  List<_KeyDef> _keys = <_KeyDef>[];
  final Set<int> _pressed = <int>{};
  final Set<String> _joyDirs = <String>{};
  Offset _joyKnob = Offset.zero;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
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
          _joystick = data['joystick'] != false;
          final list = data['keys'];
          if (list is List) {
            final keys = <_KeyDef>[];
            for (final item in list) {
              final k = _KeyDef.fromJson(item);
              if (k != null) keys.add(k);
            }
            if (keys.isNotEmpty) _keys = keys;
          }
        }
      }
    } catch (_) {}
    if (_keys.isEmpty) _keys = _defaultKeys();
    _loaded = true;
  }

  void _save() {
    try {
      final data = <String, dynamic>{
        'visible': _visible,
        'joystick': _joystick,
        'keys': _keys.map((e) => e.toJson()).toList(),
      };
      bind.mainSetLocalOption(key: _kCustomKeysOption, value: jsonEncode(data));
    } catch (_) {}
  }

  void _sendDown(int index) {
    final parts =
        _keys[index].spec.split('+').where((e) => e.isNotEmpty).toList();
    final im = widget.inputModel;
    for (final p in parts) {
      if (p == 'MOUSE_LEFT') {
        im.tapDown(MouseButtons.left);
      } else if (p == 'MOUSE_RIGHT') {
        im.tapDown(MouseButtons.right);
      } else if (p == 'MOUSE_MIDDLE') {
        im.tapDown(MouseButtons.middle);
      } else {
        if (p == 'VK_SHIFT') {
          im.shift = true;
        } else if (p == 'VK_CONTROL') {
          im.ctrl = true;
        } else if (p == 'VK_MENU') {
          im.alt = true;
        }
        im.inputKey(p, down: true, press: false);
      }
    }
  }

  void _sendUp(int index) {
    final parts =
        _keys[index].spec.split('+').where((e) => e.isNotEmpty).toList();
    final im = widget.inputModel;
    for (final p in parts.reversed) {
      if (p == 'MOUSE_LEFT') {
        im.tapUp(MouseButtons.left);
      } else if (p == 'MOUSE_RIGHT') {
        im.tapUp(MouseButtons.right);
      } else if (p == 'MOUSE_MIDDLE') {
        im.tapUp(MouseButtons.middle);
      } else {
        im.inputKey(p, down: false, press: false);
        if (p == 'VK_SHIFT') {
          im.shift = false;
        } else if (p == 'VK_CONTROL') {
          im.ctrl = false;
        } else if (p == 'VK_MENU') {
          im.alt = false;
        }
      }
    }
  }

  void _down(int index) {
    if (_editing) return;
    if (index < 0 || index >= _keys.length) return;
    if (_pressed.contains(index)) return;
    _pressed.add(index);
    _sendDown(index);
    if (mounted) {
      setState(() {});
    }
  }

  void _up(int index, {bool rebuild = true}) {
    if (!_pressed.remove(index)) return;
    if (index < 0 || index >= _keys.length) return;
    _sendUp(index);
    if (rebuild && mounted) {
      setState(() {});
    }
  }

  void _joyReset({bool rebuild = true}) {
    if (_joyDirs.isNotEmpty) {
      final im = widget.inputModel;
      for (final k in _joyDirs.toList()) {
        im.inputKey(k, down: false, press: false);
      }
      _joyDirs.clear();
    }
    _joyKnob = Offset.zero;
    if (rebuild && mounted) {
      setState(() {});
    }
  }

  void _releaseAll({bool rebuild = true}) {
    final indices = _pressed.toList();
    for (final i in indices) {
      _up(i, rebuild: false);
    }
    _joyReset(rebuild: false);
    if (rebuild && mounted) {
      setState(() {});
    }
  }

  void _deleteKey(int index) {
    if (index < 0 || index >= _keys.length) return;
    _releaseAll(rebuild: false);
    setState(() {
      _keys.removeAt(index);
    });
    _save();
  }

  void _resetLayout() {
    _releaseAll(rebuild: false);
    setState(() {
      _keys = _defaultKeys();
      _joystick = true;
    });
    _save();
  }

  void _addKey(String label, String spec) {
    setState(() {
      final n = _keys.length % 5;
      _keys.add(_KeyDef(label, spec, 0.5, _clamp01(0.45 + n * 0.08)));
    });
    _save();
  }

  void _showAddKeyDialog() {
    final List<List<String>> keyChoices = <List<String>>[
      <String>['W', 'VK_W'],
      <String>['A', 'VK_A'],
      <String>['S', 'VK_S'],
      <String>['D', 'VK_D'],
      <String>['Q', 'VK_Q'],
      <String>['E', 'VK_E'],
      <String>['R', 'VK_R'],
      <String>['F', 'VK_F'],
      <String>['G', 'VK_G'],
      <String>['C', 'VK_C'],
      <String>['V', 'VK_V'],
      <String>['Z', 'VK_Z'],
      <String>['X', 'VK_X'],
      <String>['1', 'VK_1'],
      <String>['2', 'VK_2'],
      <String>['3', 'VK_3'],
      <String>['4', 'VK_4'],
      <String>['5', 'VK_5'],
      <String>['Space', 'VK_SPACE'],
      <String>['Shift', 'VK_SHIFT'],
      <String>['Ctrl', 'VK_CONTROL'],
      <String>['Alt', 'VK_MENU'],
      <String>['Enter', 'VK_ENTER'],
      <String>['Esc', 'VK_ESCAPE'],
      <String>['Tab', 'VK_TAB'],
      <String>['Back', 'VK_BACK'],
      <String>['Up', 'VK_UP'],
      <String>['Down', 'VK_DOWN'],
      <String>['Left', 'VK_LEFT'],
      <String>['Right', 'VK_RIGHT'],
      <String>['F1', 'VK_F1'],
      <String>['F2', 'VK_F2'],
      <String>['F3', 'VK_F3'],
      <String>['F4', 'VK_F4'],
      <String>['左键', 'MOUSE_LEFT'],
      <String>['右键', 'MOUSE_RIGHT'],
      <String>['中键', 'MOUSE_MIDDLE'],
    ];
    final Set<String> mods = <String>{};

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
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xCC1E88E5)
                        : const Color(0x33FFFFFF),
                    borderRadius: BorderRadius.circular(16),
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
              title: const Text(
                '添加按键',
                style: TextStyle(color: Colors.white, fontSize: 16),
              ),
              content: SizedBox(
                width: 300,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        '先选组合键修饰（可多选），再点下面的按键：',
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
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: keyChoices.map<Widget>((c) {
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              final String spec;
                              final String label;
                              if (c[1].startsWith('MOUSE_')) {
                                spec = c[1];
                                label = c[0];
                              } else if (mods.isEmpty) {
                                spec = c[1];
                                label = c[0];
                              } else {
                                final modList = <String>[
                                  if (mods.contains('VK_CONTROL')) 'VK_CONTROL',
                                  if (mods.contains('VK_SHIFT')) 'VK_SHIFT',
                                  if (mods.contains('VK_MENU')) 'VK_MENU',
                                ];
                                spec = '${modList.join('+')}+${c[1]}';
                                label =
                                    '${modList.map(_prettyName).join('+')}+${c[0]}';
                              }
                              Navigator.of(ctx).pop();
                              _addKey(label, spec);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0x33FFFFFF),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                c[0],
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 13),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  double _keyWidth(String label, double unit) {
    final len = label.length;
    if (len <= 1) return unit;
    if (len <= 4) return unit * 1.45;
    return unit * 1.9;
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
          style: const TextStyle(color: Colors.white, fontSize: 13),
        ),
      ),
    );
  }

  Widget _buildEditBar() {
    return Positioned(
      left: 8,
      right: 8,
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
              _barButton('添加按键', _showAddKeyDialog),
              const SizedBox(width: 4),
              _barButton(_joystick ? '摇杆:开' : '摇杆:关', () {
                setState(() {
                  _joystick = !_joystick;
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

  Widget _buildToggle(double h) {
    return Positioned(
      right: 4,
      top: h * 0.36,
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

  void _joyUpdate(Offset local, double r) {
    final center = Offset(r, r);
    var d = local - center;
    final maxLen = r * 0.6;
    final len = d.distance;
    if (len > maxLen && len > 0) {
      d = d / len * maxLen;
    }
    final thr = maxLen * 0.45;
    final dirs = <String>{};
    if (d.dy < -thr) dirs.add('VK_W');
    if (d.dy > thr) dirs.add('VK_S');
    if (d.dx < -thr) dirs.add('VK_A');
    if (d.dx > thr) dirs.add('VK_D');
    final im = widget.inputModel;
    for (final k in _joyDirs.toList()) {
      if (!dirs.contains(k)) {
        im.inputKey(k, down: false, press: false);
        _joyDirs.remove(k);
      }
    }
    for (final k in dirs) {
      if (!_joyDirs.contains(k)) {
        im.inputKey(k, down: true, press: false);
        _joyDirs.add(k);
      }
    }
    setState(() {
      _joyKnob = d;
    });
  }

  Widget _buildJoystick(double size) {
    final r = size / 2;
    return Positioned(
      left: 10,
      bottom: 10,
      width: size,
      height: size,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (d) => _joyUpdate(d.localPosition, r),
        onPanUpdate: (d) => _joyUpdate(d.localPosition, r),
        onPanEnd: (_) => _joyReset(),
        onPanCancel: () => _joyReset(),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0x33000000),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0x66FFFFFF), width: 1.2),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Transform.translate(
                offset: _joyKnob,
                child: Container(
                  width: size * 0.38,
                  height: size * 0.38,
                  decoration: BoxDecoration(
                    color: _joyKnob == Offset.zero
                        ? const Color(0x66FFFFFF)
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

  Widget _buildKey(int index, double unit, double w, double h) {
    final k = _keys[index];
    final bw = _keyWidth(k.label, unit);
    final bh = unit;
    final left = _clampD(k.x * w - bw / 2, 0.0, w - bw);
    final top = _clampD(k.y * h - bh / 2, 0.0, h - bh);
    final pressed = _pressed.contains(index);
    final fontSize = _clampD(unit * 0.32, 11.0, 19.0);

    final body = Container(
      decoration: BoxDecoration(
        color: pressed ? const Color(0xCC1E88E5) : const Color(0x88000000),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _editing ? const Color(0xFFFFC107) : const Color(0x55FFFFFF),
          width: _editing ? 1.6 : 1.0,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        k.label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

    if (_editing) {
      final cell = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) {
          setState(() {
            k.x = _clamp01(k.x + details.delta.dx / w);
            k.y = _clamp01(k.y + details.delta.dy / h);
          });
        },
        onPanEnd: (_) => _save(),
        onPanCancel: _save,
        child: Stack(
          children: <Widget>[
            Positioned.fill(child: body),
            Positioned(
              right: 0,
              top: 0,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _deleteKey(index),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: const BoxDecoration(
                    color: Color(0xFFE53935),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.close, size: 14, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      );
      return Positioned(
          left: left, top: top, width: bw, height: bh, child: cell);
    }

    final cell = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _down(index),
      onPointerUp: (_) => _up(index),
      onPointerCancel: (_) => _up(index),
      child: body,
    );
    return Positioned(left: left, top: top, width: bw, height: bh, child: cell);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        if (w <= 0 || h <= 0) return const SizedBox.shrink();
        final base = w < h ? w : h;
        final unit = (base * 0.155).clamp(46.0, 84.0).toDouble();
        final children = <Widget>[];
        if (_visible) {
          if (_joystick) {
            final js = (base * 0.44).clamp(132.0, 190.0).toDouble();
            children.add(_buildJoystick(js));
          }
          for (var i = 0; i < _keys.length; i++) {
            children.add(_buildKey(i, unit, w, h));
          }
        }
        if (_editing) {
          children.add(_buildEditBar());
        }
        children.add(_buildToggle(h));
        return Stack(children: children);
      },
    );
  }
}
