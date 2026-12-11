import 'package:device_root_signals/device_root_signals.dart';
import 'package:flutter/material.dart';

void main() => runApp(const MaterialApp(home: SignalScreen()));

class SignalScreen extends StatefulWidget {
  const SignalScreen({super.key});

  @override
  State<SignalScreen> createState() => _SignalScreenState();
}

class _SignalScreenState extends State<SignalScreen> {
  RootSignalReport? _report;
  bool _checking = false;

  Future<void> _check() async {
    setState(() => _checking = true);
    final report = await const DeviceRootSignals().check();
    if (!mounted) return;
    setState(() {
      _report = report;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return Scaffold(
      appBar: AppBar(title: const Text('Device root signals')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton(
            onPressed: _checking ? null : _check,
            child: Text(_checking ? 'Checking…' : 'Check local signals'),
          ),
          if (report != null) ...[
            const SizedBox(height: 16),
            Text(switch (report.status) {
              RootSignalStatus.evidenceFound => 'Evidence found',
              RootSignalStatus.noEvidence =>
                'No evidence observed. This does not establish a clean device.',
              RootSignalStatus.unsupported => 'Checks unavailable on this host',
              RootSignalStatus.failed =>
                'Check failed (${report.failure?.name})',
            }),
            if (report.evidence.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('Evidence'),
              for (final signal in report.evidence)
                Text('${signal.id} (${signal.strength.name})'),
            ],
            if (report.observations.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('Weak observations'),
              for (final signal in report.observations) Text(signal.id),
            ],
          ],
        ],
      ),
    );
  }
}
