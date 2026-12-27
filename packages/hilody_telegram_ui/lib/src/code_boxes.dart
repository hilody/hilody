import 'dart:math';

import 'package:flutter/services.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// A code of [length] digits as boxes, over one field that is not seen. The
/// keyboard neither suggests nor learns it.
class CodeBoxes extends StatelessWidget {
  const CodeBoxes({
    super.key,
    required this.controller,
    required this.length,
    required this.label,
    required this.onChanged,
    required this.onSubmitted,
    this.enabled = true,
    this.bad = false,
  });

  final TextEditingController controller;
  final int length;
  final String label;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final bool enabled;
  final bool bad;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: ConstrainedBox(
        // 56 a box where there is room.
        constraints: BoxConstraints(maxWidth: length * 56),
        child: Stack(
          children: [
            ExcludeSemantics(
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) {
                  final text = controller.text;
                  return Row(
                    spacing: KSpace.x2,
                    children: [
                      for (var i = 0; i < length; i++)
                        Expanded(
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 56),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: KRadius.xs,
                              border: Border.all(
                                color: bad
                                    ? scheme.error
                                    : enabled &&
                                          i == min(text.length, length - 1)
                                    ? scheme.primary
                                    : scheme.outline,
                              ),
                            ),
                            child: Text(
                              i < text.length ? text[i] : '',
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            Positioned.fill(
              child: Semantics(
                label: label,
                child: TextField(
                  controller: controller,
                  enabled: enabled,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  autofillHints: null,
                  showCursor: false,
                  style: const TextStyle(color: Colors.transparent),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(length),
                  ],
                  // None of the theme's outlines or fill over the boxes.
                  decoration: const InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                  ),
                  // The cursor is not seen: it stays after the last digit.
                  onTap: () => controller.selection = TextSelection.collapsed(
                    offset: controller.text.length,
                  ),
                  onChanged: onChanged,
                  onSubmitted: (_) => onSubmitted(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
