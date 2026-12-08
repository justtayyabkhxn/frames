import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'api.dart';
import 'motion.dart';

/// First screen: pair with Frames on the PC by scanning its QR code or typing the address and code.
class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key, required this.onConnected});
  final VoidCallback onConnected;
  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  final _address = TextEditingController();
  final _code = TextEditingController();
  var _busy = false;
  var _manual = false;
  String? _error;

  Future<void> _connect(String text, [String? code]) async {
    final parsed = Api.parse(text, code);
    if (parsed == null) {
      return setState(() => _error = 'That doesn\'t look like a Frames address and pairing code.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.connect(parsed.$1, parsed.$2);
      widget.onConnected();
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    final text = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _Scanner()));
    if (text != null) await _connect(text);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: scheme.surfaceContainer,
      body: SafeArea(
        // The screen rises in gently on first open
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: animDur(context, durLong),
          curve: emphasized,
          builder: (context, v, child) => Opacity(
            opacity: v,
            child: Transform.translate(offset: Offset(0, 24 * (1 - v)), child: child),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            children: [
              const Center(child: FramesLogo(size: 72)),
              const SizedBox(height: 12),
              Text(
                'Frames',
                textAlign: TextAlign.center,
                style: text.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontVariations: const [FontVariation('wght', 700)],
                ),
              ),
              const SizedBox(height: 24),
              Text('Connect to your PC', textAlign: TextAlign.center, style: text.headlineMedium),
              const SizedBox(height: 8),
              Text(
                'Your photo library from your PC, on your phone.\nNothing leaves your home network.',
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 32),
              _Step(n: 1, text: 'Start Frames on your PC (frames.cmd).'),
              _Step(n: 2, text: 'Connect this phone to the same Wi-Fi.'),
              _Step(n: 3, text: 'Scan the QR code shown in the Frames window.'),
              const SizedBox(height: 32),
              FilledButton.icon(
                onPressed: _busy ? null : _scan,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan QR code'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => setState(() => _manual = !_manual),
                icon: const Icon(Icons.keyboard_outlined),
                label: const Text('Enter address instead'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              ),
              AnimatedSize(
                duration: animDur(context, durMedium),
                curve: emphasized,
                child: !_manual
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Column(
                          children: [
                            TextField(
                              controller: _address,
                              keyboardType: TextInputType.url,
                              decoration: const InputDecoration(labelText: 'Address', hintText: '192.168.1.23:7310'),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _code,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(labelText: 'Pairing code', hintText: 'ABCD-EFGH-JKMN'),
                              onSubmitted: (_) => _connect(_address.text, _code.text),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.tonal(
                              onPressed: _busy ? null : () => _connect(_address.text, _code.text),
                              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                              child: const Text('Connect'),
                            ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 24),
              if (_busy) const Center(child: CircularProgressIndicator()),
              if (_error != null)
                Card(
                  color: scheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(_error!, style: TextStyle(color: scheme.onErrorContainer)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.n, required this.text});
  final int n;
  final String text;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: scheme.primaryContainer,
            child: Text('$n', style: TextStyle(fontSize: 13, color: scheme.onPrimaryContainer)),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class _Scanner extends StatefulWidget {
  const _Scanner();
  @override
  State<_Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<_Scanner> {
  var _done = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      title: const Text('Scan the code on your PC'),
      backgroundColor: Colors.transparent,
      foregroundColor: Colors.white,
    ),
    extendBodyBehindAppBar: true,
    body: Stack(
      children: [
        MobileScanner(
          onDetect: (capture) {
            final value = capture.barcodes.firstOrNull?.rawValue;
            if (_done || value == null || Api.parse(value) == null) return;
            _done = true;
            Navigator.pop(context, value);
          },
        ),
        Center(
          child: Container(
            width: 260,
            height: 260,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 3),
              borderRadius: BorderRadius.circular(24),
            ),
          ),
        ),
      ],
    ),
  );
}

/// The app icon's mark: two stacked photo frames, the front one holding a landscape (108-unit design grid).
class FramesLogo extends StatelessWidget {
  const FramesLogo({super.key, this.size = 32});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _LogoPainter());
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // The art spans 28..80 of the icon's 108 grid: scale that span to the widget
    final k = size.width / 56;
    canvas.scale(k);
    canvas.translate(-26, -24);
    RRect box(double l, double t, double r, double b, double rad) => RRect.fromLTRBR(l, t, r, b, Radius.circular(rad));
    Paint grad(Rect r, List<Color> c, {bool vertical = false}) => Paint()
      ..shader = LinearGradient(
        begin: vertical ? Alignment.topCenter : Alignment.topLeft,
        end: vertical ? Alignment.bottomCenter : Alignment.bottomRight,
        colors: c,
      ).createShader(r);

    canvas.save();
    canvas.translate(54, 54);
    canvas.rotate(-12 * 3.14159265 / 180);
    canvas.translate(-54, -54);
    final back = box(32, 30, 80, 70, 6);
    canvas.drawRRect(back, grad(back.outerRect, const [Color(0xFFFF5CCD), Color(0xFF7C5CFF)]));
    canvas.restore();

    canvas.drawRRect(box(28, 38, 80, 78, 6), Paint()..color = Colors.white);
    final photo = box(32, 42, 76, 74, 3);
    canvas.save();
    canvas.clipRRect(photo);
    canvas.drawRect(
      photo.outerRect,
      grad(photo.outerRect, const [Color(0xFF00E5FF), Color(0xFF7C5CFF)], vertical: true),
    );
    canvas.drawCircle(const Offset(65, 51), 4, Paint()..color = const Color(0xFFFFD666));
    canvas.drawPath(
      Path()
        ..moveTo(32, 71)
        ..lineTo(46, 55)
        ..lineTo(55, 65)
        ..lineTo(61, 59)
        ..lineTo(76, 73)
        ..lineTo(76, 74)
        ..lineTo(32, 74)
        ..close(),
      Paint()..color = const Color(0xD91B1240),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_) => false;
}
