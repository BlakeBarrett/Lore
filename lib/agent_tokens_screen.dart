// Agent-token management screen (owner decision 2026-12-14).
//
// Reached from the drawer's account section. Lists the signed-in user's
// agents (server: GET /v1/agents), issues new ones (POST /v1/agents — the
// plaintext token is shown EXACTLY once, in a dialog with a copy button),
// and revokes them (POST /v1/agents/<slug>/revoke, with confirmation).
//
// The token is a bearer credential: the warning copy stresses secrecy,
// and nothing here ever logs or persists it beyond the clipboard the user
// explicitly triggers.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_config.dart';
import 'l10n/app_localizations.dart';
import 'repo/agents_api.dart';

class AgentTokensScreen extends StatefulWidget {
  const AgentTokensScreen({super.key});

  /// Pushes the screen onto the nearest navigator (same mechanism as the
  /// privacy policy screen — SPA route, not a hosting path).
  static void show(final BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (final _) => const AgentTokensScreen(),
    ));
  }

  @override
  State<AgentTokensScreen> createState() => _AgentTokensScreenState();
}

class _AgentTokensScreenState extends State<AgentTokensScreen> {
  final AgentsApi _api = AgentsApi();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _slug = TextEditingController();

  List<Map<String, dynamic>> _agents = <Map<String, dynamic>>[];
  bool _loading = true;
  bool _creating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _slug.dispose();
    _api.close();
    super.dispose();
  }

  Future<void> _load() async {
    final user = AppConfig.currentUser;
    if (user == null) {
      setState(() => _loading = false);
      return;
    }
    try {
      final agents = await _api.listAgents(user);
      if (!mounted) return;
      setState(() {
        _agents = agents;
        _loading = false;
        _error = null;
      });
    } on AgentsApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not reach the Lore server.';
      });
    }
  }

  Future<void> _create() async {
    final user = AppConfig.currentUser;
    if (user == null || _creating) return;
    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      final issued = await _api.createAgent(
        user,
        displayName: _name.text.trim(),
        slug: _slug.text.trim().toLowerCase(),
      );
      if (!mounted) return;
      _name.clear();
      _slug.clear();
      await _showTokenDialog(issued.token);
      await _load();
    } on AgentsApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not reach the Lore server.');
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _revoke(final Map<String, dynamic> agent) async {
    final user = AppConfig.currentUser;
    if (user == null) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (final context) => AlertDialog(
        title: Text(l10n?.agentTokensRevokeConfirmTitle ??
            'Revoke this agent token?'),
        content: Text(l10n?.agentTokensRevokeConfirmBody ?? ''),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n?.cancel ?? 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              l10n?.agentTokensRevoke ?? 'Revoke',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _api.revokeAgent(user, agent['slug']! as String);
      await _load();
    } on AgentsApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not reach the Lore server.');
    }
  }

  /// The one and only display of a fresh token: selectable text + copy.
  Future<void> _showTokenDialog(final String token) async {
    final l10n = AppLocalizations.of(context);
    await showDialog<void>(
      context: context,
      builder: (final context) => AlertDialog(
        title: Text(l10n?.agentTokensNew ?? 'New agent token'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(l10n?.agentTokensShownOnce ?? ''),
            const SizedBox(height: 12),
            SelectableText(
              token,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton.icon(
            icon: const Icon(Icons.copy),
            label: Text(l10n?.agentTokensCopy ?? 'Copy token'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: token));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                    content: Text(
                        l10n?.agentTokensCopied ?? 'Token copied.')),
              );
            },
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n?.close ?? 'Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(final BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final user = AppConfig.currentUser;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).primaryColor,
        iconTheme: Theme.of(context).primaryIconTheme,
        // Title styled like every other primary app bar (LoreAppBar /
        // PrivacyPolicyScreen): white on the primary colour, not the
        // default dark title style.
        title: Text(
          l10n?.agentTokens ?? 'Agent tokens',
          overflow: TextOverflow.fade,
          style: Theme.of(context).primaryTextTheme.titleLarge,
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Body copy styled like PrivacyPolicyScreen: paragraphs
                  // bodyLarge, section heading titleLarge, hints bodyMedium.
                  Text(l10n?.agentTokensIntro ?? '',
                      style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 16),
                  if (_error != null) ...<Widget>[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onErrorContainer)),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_loading)
                    const Center(child: CircularProgressIndicator())
                  else if (_agents.isEmpty)
                    Text(l10n?.agentTokensEmpty ?? '',
                        style: Theme.of(context).textTheme.bodyMedium)
                  else
                    ..._agents.map(_agentRow),
                  const Divider(height: 32),
                  Text(l10n?.agentTokensNew ?? 'New agent token',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _name,
                    decoration: InputDecoration(
                      labelText: l10n?.agentTokensNameLabel,
                      helperText: l10n?.agentTokensNameHint,
                    ),
                    enabled: !_creating,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _slug,
                    decoration: InputDecoration(
                      labelText: l10n?.agentTokensSlugLabel,
                      helperText: l10n?.agentTokensSlugHint,
                    ),
                    enabled: !_creating,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: (user == null || _creating) ? null : _create,
                    child: Text(
                        l10n?.agentTokensCreate ?? 'Create token'),
                  ),
                  const SizedBox(height: 12),
                  // Name-vs-slug best practices (owner report 2026-12-16:
                  // the two fields' roles were unclear).
                  Text(l10n?.agentTokensNamingHelp ?? '',
                      style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _agentRow(final Map<String, dynamic> agent) {
    final l10n = AppLocalizations.of(context);
    final revoked = agent['revokedAt'] != null;
    final slug = agent['slug']! as String;
    final name = (agent['displayName'] ?? slug) as String;
    return Card(
      child: ListTile(
        leading: Icon(revoked ? Icons.block : Icons.smart_toy_outlined),
        title: Text(name),
        subtitle: Text(slug),
        trailing: revoked
            ? Chip(
                label: Text(l10n?.agentTokensRevoked ?? 'Revoked'),
                side: BorderSide(
                    color: Theme.of(context).colorScheme.outline),
              )
            : TextButton(
                onPressed: () => _revoke(agent),
                child: Text(
                  l10n?.agentTokensRevoke ?? 'Revoke',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.error),
                ),
              ),
      ),
    );
  }
}