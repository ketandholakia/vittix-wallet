import 'package:flutter/material.dart';
import 'package:vittix_wallet/core/utils/app_logger.dart';

/// Keeps wallet screens and background work behind successful initialization.
class WalletStartupGate extends StatefulWidget {
  const WalletStartupGate({
    required this.initialize,
    required this.onReady,
    required this.loading,
    required this.child,
    super.key,
  });

  final Future<void> Function() initialize;
  final Future<void> Function() onReady;
  final Widget loading;
  final Widget child;

  @override
  State<WalletStartupGate> createState() => _WalletStartupGateState();
}

class _WalletStartupGateState extends State<WalletStartupGate> {
  bool _ready = false;
  bool _failed = false;
  bool _initializing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  Future<void> _initialize() async {
    if (!mounted || _initializing || _ready) {
      return;
    }
    setState(() {
      _failed = false;
      _initializing = true;
    });
    try {
      await widget.initialize();
    } on Object catch (error, stackTrace) {
      AppLogger.error('Wallet initialization failed', error, stackTrace);
      if (mounted) {
        setState(() {
          _failed = true;
          _initializing = false;
        });
      }
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _ready = true;
      _initializing = false;
    });
    try {
      await widget.onReady();
    } on Object catch (error, stackTrace) {
      // A background-job failure must not hide an already available wallet.
      AppLogger.error('Background startup work failed', error, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) {
      return widget.child;
    }
    if (!_failed) {
      return widget.loading;
    }
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Could not load your wallet'),
            const SizedBox(height: 12),
            const Text('Please retry to open your wallet.'),
            const SizedBox(height: 12),
            FilledButton(onPressed: _initialize, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
