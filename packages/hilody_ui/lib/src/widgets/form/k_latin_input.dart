import 'package:flutter/services.dart';

/// What a Latin-only text field holds. The field asks the keyboard for plain
/// characters: no autocorrect, no personalised learning and, but for [email],
/// no suggestions, so an input method (e.g. a Vietnamese one) does not rewrite
/// the text.
enum KLatinInput {
  /// A web address.
  url(TextInputType.url),

  /// An email address.
  email(TextInputType.emailAddress),

  /// An identifier, key or token, such as a model id or an API key.
  code(TextInputType.visiblePassword),

  /// A whole number typed as it is, such as a port.
  digits(TextInputType.number),

  /// A phone number with its `+`.
  phone(TextInputType.phone);

  const KLatinInput(this.keyboard);

  /// The keyboard that goes with this kind of text.
  final TextInputType keyboard;
}
