import 'package:flutter/material.dart';
import 'package:kazumi/pico/player/pico_control_style.dart';
import 'package:kazumi/pico/stereo/pico_stereo.dart';

/// The switch for the player's 3D mode. Takes no room where 3D cannot be had.
class PicoStereoSwitch extends StatelessWidget {
  const PicoStereoSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final stereo = PicoStereo.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([stereo.possible, stereo.wanted]),
      builder: (context, _) {
        if (!stereo.possible.value) return const SizedBox.shrink();
        final on = stereo.wanted.value;
        return Tooltip(
          message: on ? '回到 2D' : '2D 转 3D（实验性）',
          child: TextButton(
            onPressed: stereo.toggle,
            child: Text('3D', style: picoControlWord(context, lit: on)),
          ),
        );
      },
    );
  }
}
