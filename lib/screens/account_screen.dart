import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/duplicate_pair.dart';
import '../services/account_service.dart';
import '../services/sync_service.dart';
import '../theme.dart';
import '../widgets/backup_panel.dart';
import '../widgets/panel.dart';
import 'duplicates_screen.dart';

enum _Step { signIn, create, confirm, forgot, reset }

const _minPasswordLength = 8;

class AccountScreen extends StatefulWidget {
  // Tests pass their own; the app opens the shared ones
  final AccountService? service;
  final SyncService? sync;

  const AccountScreen({super.key, this.service, this.sync});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _codeController = TextEditingController();

  AccountService? _service;
  late SyncService _sync;
  StreamSubscription<void>? _changes;
  _Step _step = _Step.signIn;
  bool _busy = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _changes?.cancel();
    if (_service != null) _sync.status.removeListener(_onSyncStatus);
    _emailController.dispose();
    _passwordController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      final service = widget.service ?? await AccountService.open();
      if (!mounted) return;
      _changes = service.changes.listen((_) {
        if (mounted) setState(() {});
      }, onError: (_) {});
      setState(() {
        _sync = widget.sync ?? SyncService.shared(service.client);
        _service = service;
      });
      _sync.status.addListener(_onSyncStatus);
    } catch (e) {
      if (mounted) setState(() => _error = 'Accounts could not be opened.\n$e');
    }
  }

  void _onSyncStatus() {
    if (mounted) setState(() {});
  }

  void _goTo(_Step step, {String? notice}) {
    setState(() {
      _step = step;
      _error = null;
      _notice = notice;
      _codeController.clear();
      _passwordController.clear();
    });
  }

  // Runs one action at a time and shows any problem on the page
  Future<void> _run(Future<void> Function(AccountService service) action) async {
    final service = _service;
    if (_busy || service == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action(service);
    } on AccountError catch (e) {
      if (!mounted) return;
      if (e.needsConfirmation) _goTo(_Step.confirm);
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _submit() {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final code = _codeController.text.trim();

    final needsCode = _step == _Step.confirm || _step == _Step.reset;
    final choosesPassword = _step == _Step.create || _step == _Step.reset;
    String? problem;
    if (!email.contains('@')) {
      problem = 'Enter your email address.';
    } else if (needsCode && code.isEmpty) {
      problem = 'Enter the code from the email.';
    } else if (_step == _Step.signIn && password.isEmpty) {
      problem = 'Enter your password.';
    } else if (choosesPassword && password.length < _minPasswordLength) {
      problem = 'Use a password with at least $_minPasswordLength characters.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    _run((service) async {
      switch (_step) {
        case _Step.signIn:
          await service.signIn(email, password);
          if (mounted) _goTo(_Step.signIn);
        case _Step.create:
          final needsCode = await service.createAccount(email, password);
          if (mounted) _goTo(needsCode ? _Step.confirm : _Step.signIn);
        case _Step.confirm:
          await service.confirmEmail(email, code);
          if (mounted) _goTo(_Step.signIn);
        case _Step.forgot:
          await service.sendPasswordReset(email);
          if (mounted) _goTo(_Step.reset);
        case _Step.reset:
          await service.resetPassword(email, code, password);
          if (mounted) _goTo(_Step.signIn, notice: 'Your password was changed.');
      }
    });
  }

  void _syncNow() => _run((_) async {
    SyncResult result;
    try {
      result = await _sync.sync();
    } on AccountError catch (e) {
      if (!e.differentAccount || !mounted || !await _confirmRelink()) rethrow;
      await _sync.relink();
      result = await _sync.sync();
    }

    if (result.duplicates.isNotEmpty && mounted) {
      final choices = await Navigator.push<Map<DuplicatePair, DuplicateChoice>>(
        context,
        MaterialPageRoute(
          builder: (context) => DuplicatesScreen(pairs: result.duplicates),
        ),
      );
      if (choices != null) {
        await _sync.resolveDuplicates(choices);
        result = await _sync.sync();
      }
    }

    if (!mounted) return;
    if (result.problems.isEmpty &&
        result.duplicates.isEmpty &&
        result.pictureProblem == null &&
        result.goalProblem == null) {
      setState(() => _notice = 'Your library is up to date.');
    }
  });

  static String _describeTime(DateTime? time) {
    if (time == null) return 'Not synced yet';
    final minutes = DateTime.now().difference(time).inMinutes;
    if (minutes < 1) return 'Last synced just now';
    if (minutes < 60) {
      return 'Last synced $minutes minute${minutes == 1 ? '' : 's'} ago';
    }
    final minute = time.minute.toString().padLeft(2, '0');
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
    return 'Last synced ${time.month}/${time.day}/${time.year} at '
        '$hour:$minute ${time.hour < 12 ? 'AM' : 'PM'}';
  }

  Future<bool> _confirmRelink() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Use this library with this account?'),
        content: Text(
          'The books on this device were synced with a different account. If '
          'they aren\'t yours, choose Cancel.\n\nIf you continue, they will be '
          'added to ${_service?.email}. The other account keeps its online '
          'copy, but this device will stop syncing with it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Add to this account'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This permanently deletes your account and the copy of your library '
          'stored online. Books on this device are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: context.colors.danger),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run((service) async {
      await service.deleteAccount();
      // Lets this library be used with a new account later
      await _sync.unlink();
      if (mounted) _goTo(_Step.signIn, notice: 'Your account was deleted.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final email = _service?.email;
    // Entering a reset code signs the user in before the password is changed,
    // so stay on that step until it's finished
    final signedIn = email != null && _step != _Step.reset;

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(40, 32, 40, 40),
        children: [
          Text('Account', style: heading(38)),
          const SizedBox(height: 28),
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                children: [
                  if (_service == null)
                    _buildOpening()
                  else
                    Panel(child: signedIn ? _buildSignedIn(email) : _buildForm()),
                  const SizedBox(height: 24),
                  BackupPanel(syncFirst: signedIn ? () => _sync.sync() : null),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOpening() {
    if (_error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      children: [
        Text(_error!, textAlign: TextAlign.center),
        TextButton(onPressed: _open, child: const Text('Try again')),
      ],
    );
  }

  Widget _buildSignedIn(String email) {
    final status = _sync.status.value;
    final quiet = TextStyle(color: context.colors.muted, fontSize: 16);
    final divider = Divider(height: 48, thickness: 2, color: context.colors.line);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Signed In', style: heading(24)),
        const SizedBox(height: 14),
        _buildRow(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                email,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
              const SizedBox(height: 4),
              Text(
                status.running ? 'Syncing...' : _describeTime(status.lastSynced),
                style: quiet,
              ),
            ],
          ),
          ElevatedButton.icon(
            onPressed: _busy ? null : _syncNow,
            icon: const Icon(Icons.sync),
            label: Text(_busy ? 'Please wait...' : 'Sync now'),
          ),
        ),
        if (status.waiting > 0) ...[
          const SizedBox(height: 16),
          Text(
            '${status.waiting == 1 ? '1 book is' : '${status.waiting} books are'} '
            'on this device and online. Press Sync now to choose whether to '
            'combine them.',
          ),
        ],
        ..._buildMessages(syncError: status.error),
        divider,
        _buildRow(
          Text('Signing out keeps the books on this device.', style: quiet),
          OutlinedButton(
            onPressed: _busy ? null : () => _run((service) => service.signOut()),
            child: const Text('Sign out'),
          ),
        ),
        divider,
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: context.colors.danger),
          onPressed: _busy ? null : _confirmDelete,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Delete account'),
        ),
      ],
    );
  }

  // Puts the button beside the text, or under it when there's little room
  Widget _buildRow(Widget text, Widget button) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth < 420
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [text, const SizedBox(height: 14), button],
          )
        : Row(
            children: [
              Expanded(child: text),
              const SizedBox(width: 20),
              button,
            ],
          ),
  );

  Widget _buildForm() {
    final (title, help, button) = switch (_step) {
      _Step.signIn => (
        'Sign In',
        'An account is optional. It keeps your library the same on all your devices.',
        'Sign in',
      ),
      _Step.create => (
        'Create Account',
        'Your synced books are stored online. Other users can\'t see them, but '
            'the person who runs Pooks\' Books technically could.',
        'Create account',
      ),
      _Step.confirm => (
        'Confirm Your Email',
        'Enter the code we emailed you. If the email has a link instead, click '
            'it, then come back and sign in.',
        'Confirm',
      ),
      _Step.forgot => (
        'Reset Password',
        'We\'ll email you a code to choose a new password.',
        'Send code',
      ),
      _Step.reset => (
        'Choose a New Password',
        'If that email has an account, a code is on its way.',
        'Change password',
      ),
    };
    final asksForCode = _step == _Step.confirm || _step == _Step.reset;
    final asksForPassword =
        _step == _Step.signIn || _step == _Step.create || _step == _Step.reset;
    final newPassword = _step != _Step.signIn;

    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: heading(24)),
          const SizedBox(height: 8),
          Text(help, style: TextStyle(color: context.colors.muted, fontSize: 16)),
          const SizedBox(height: 22),
          TextField(
            controller: _emailController,
            // The code belongs to this address, so don't let it change
            enabled: !_busy && !asksForCode,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            autofillHints: const [AutofillHints.email],
            decoration: roundedField(context, label: 'Email'),
            onSubmitted: (_) => _submit(),
          ),
          if (asksForCode) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _codeController,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              decoration: roundedField(context, label: 'Code'),
              onSubmitted: (_) => _submit(),
            ),
          ],
          if (asksForPassword) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _passwordController,
              enabled: !_busy,
              obscureText: true,
              autofillHints: [
                newPassword ? AutofillHints.newPassword : AutofillHints.password,
              ],
              decoration: roundedField(
                context,
                label: newPassword ? 'New password' : 'Password',
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
          ..._buildMessages(),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'Please wait...' : button),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              if (_step == _Step.signIn) ...[
                _buildLink('Create an account', () => _goTo(_Step.create)),
                _buildLink('Forgot your password?', () => _goTo(_Step.forgot)),
              ] else ...[
                _buildLink('Back to sign in', () => _goTo(_Step.signIn)),
                if (_step == _Step.confirm)
                  _buildLink(
                    'Send a new code',
                    () => _run((service) async {
                      await service.resendConfirmation(
                        _emailController.text.trim(),
                      );
                      if (mounted) {
                        setState(() => _notice = 'A new code is on its way.');
                      }
                    }),
                  ),
                if (_step == _Step.reset)
                  _buildLink('Send a new code', () => _goTo(_Step.forgot)),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLink(String label, VoidCallback onPressed) =>
      TextButton(onPressed: _busy ? null : onPressed, child: Text(label));

  List<Widget> _buildMessages({String? syncError}) => [
    if (_error ?? syncError case final error?)
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(error, style: TextStyle(color: context.colors.danger)),
      ),
    if (_notice != null)
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(_notice!),
      ),
  ];
}
