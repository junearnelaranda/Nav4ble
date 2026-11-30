import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../navable_design.dart';

/// Help box on the account screens. Opens the contact form on the NavAble
/// website, which works before anyone has an account.
class WebsiteHelpNotice extends StatelessWidget {
  const WebsiteHelpNotice({super.key, required this.title, this.open});

  static final contactUri = Uri.parse('https://navable.pages.dev/#contact');

  final String title;

  /// Opens the link; replaced in tests.
  final Future<bool> Function(Uri uri)? open;

  Future<void> _openContact(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = open != null
          ? await open!(contactUri)
          : await launchUrl(contactUri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // No browser: give them the address instead.
    }
    if (opened) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Visit navable.pages.dev and choose Contact.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(NavAbleRadius.card);
    return Semantics(
      link: true,
      child: Material(
        color: NavAblePalette.accent.withValues(alpha: 0.92),
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Color(0xFFDDE5DF)),
          borderRadius: radius,
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: () => _openContact(context),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  color: NavAblePalette.green,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: '$title\n',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: NavAblePalette.navy,
                      ),
                      children: const [
                        TextSpan(
                          text: 'Contact the NavAble team on our website.',
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            color: NavAblePalette.text,
                          ),
                        ),
                      ],
                    ),
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      letterSpacing: 0,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                const Icon(
                  Icons.open_in_new_rounded,
                  color: NavAblePalette.navy,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
