import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminAnalyticsScreen extends StatefulWidget {
  const AdminAnalyticsScreen({super.key});

  @override
  State<AdminAnalyticsScreen> createState() => _AdminAnalyticsScreenState();
}

class _AdminAnalyticsScreenState extends State<AdminAnalyticsScreen> {
  Timer? _refreshTimer;
  late Future<_UserMetrics> _metricsFuture;
  Future<List<_ActivityUser>>? _usersFuture;

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _metricsFuture = _loadMetrics();
    if (_client.auth.currentUser != null) _usersFuture = _loadActivityUsers();
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) {
        setState(() {
          _metricsFuture = _loadMetrics();
          if (_client.auth.currentUser != null) {
            _usersFuture = _loadActivityUsers();
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<_UserMetrics> _loadMetrics() async {
    final result = await _client.rpc('get_user_metrics');
    if (result is! List || result.isEmpty || result.first is! Map) {
      throw const FormatException('The metrics response was empty.');
    }
    final row = Map<String, dynamic>.from(result.first as Map);
    return _UserMetrics(
      total: _asInt(row['total_users']),
      active: _asInt(row['active_users']),
      online: _asInt(row['online_users']),
      offline: _asInt(row['offline_users']),
    );
  }

  Future<List<_ActivityUser>> _loadActivityUsers() async {
    final result = await _client.rpc('get_user_activity_lists');
    if (result is! List) {
      throw const FormatException('The user list response was invalid.');
    }
    return result.map((item) {
      final row = Map<String, dynamic>.from(item as Map);
      return _ActivityUser(
        name: (row['display_name'] as String?)?.trim().isNotEmpty == true
            ? (row['display_name'] as String).trim()
            : 'Unnamed user',
        email: row['email'] as String? ?? '',
        lastSeenAt: DateTime.tryParse(row['last_seen_at']?.toString() ?? ''),
        online: row['is_online'] == true,
      );
    }).toList();
  }

  Future<void> _showAdminLogin() async {
    final email = TextEditingController();
    final password = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Admin sign-in'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              TextField(
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Password'),
                onSubmitted: (_) =>
                    _signInAsAdmin(dialogContext, email, password),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => _signInAsAdmin(dialogContext, email, password),
            child: const Text('Sign in'),
          ),
        ],
      ),
    );
    email.dispose();
    password.dispose();
  }

  Future<void> _signInAsAdmin(
    BuildContext dialogContext,
    TextEditingController email,
    TextEditingController password,
  ) async {
    try {
      await _client.auth.signInWithPassword(
        email: email.text.trim(),
        password: password.text,
      );
      if (!mounted) return;
      Navigator.pop(dialogContext);
      setState(() => _usersFuture = _loadActivityUsers());
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Sign-in failed. Check the account details.')),
      );
    }
  }

  Future<void> _signOut() async {
    await _client.auth.signOut();
    if (mounted) setState(() => _usersFuture = null);
  }

  int _asInt(dynamic value) => int.tryParse(value.toString()) ?? 0;

  @override
  Widget build(BuildContext context) => _buildDashboard(context);

  Widget _buildDashboard(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Emu Player · Live user counts'),
        actions: [
          IconButton(
            tooltip:
                _client.auth.currentUser == null ? 'Admin sign-in' : 'Sign out',
            onPressed:
                _client.auth.currentUser == null ? _showAdminLogin : _signOut,
            icon: Icon(_client.auth.currentUser == null
                ? Icons.admin_panel_settings_outlined
                : Icons.logout),
          ),
          IconButton(
            tooltip: 'Refresh counts',
            onPressed: () => setState(() => _metricsFuture = _loadMetrics()),
            icon: const Icon(Icons.refresh),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 14,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('User activity',
                        style: theme.textTheme.headlineMedium),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xff12342f),
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(color: const Color(0xff246456)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.circle, color: Color(0xff52e0ad), size: 9),
                          SizedBox(width: 8),
                          Text(
                            'LIVE - 15s refresh',
                            style: TextStyle(
                              color: Color(0xffb7f4df),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Counts refresh every 15 seconds. Online means seen in the '
                  'last 2 minutes; active means seen in the last 30 days.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: const Color(0xffaab7cc),
                  ),
                ),
                const SizedBox(height: 24),
                Expanded(
                  child: FutureBuilder<_UserMetrics>(
                    future: _metricsFuture,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return _buildMetricsError(context, snapshot.error!);
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final metrics = snapshot.data!;
                      return LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth >= 900
                              ? 4
                              : constraints.maxWidth >= 560
                                  ? 2
                                  : 1;
                          return SingleChildScrollView(
                            child: Column(
                              children: [
                                GridView.count(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  crossAxisCount: columns,
                                  crossAxisSpacing: 16,
                                  mainAxisSpacing: 16,
                                  childAspectRatio: columns == 1 ? 2.7 : 1.45,
                                  children: [
                                    _MetricCard(
                                      title: 'Total users',
                                      value: metrics.total,
                                      icon: Icons.people_alt_outlined,
                                      color: theme.colorScheme.primary,
                                    ),
                                    _MetricCard(
                                      title: 'Active · 30 days',
                                      value: metrics.active,
                                      icon: Icons.insights_outlined,
                                      color: theme.colorScheme.tertiary,
                                    ),
                                    _MetricCard(
                                      title: 'Online now',
                                      value: metrics.online,
                                      icon: Icons.wifi,
                                      color: Colors.green.shade700,
                                    ),
                                    _MetricCard(
                                      title: 'Offline now',
                                      value: metrics.offline,
                                      icon: Icons.wifi_off,
                                      color: theme.colorScheme.secondary,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 20),
                                _buildUserLists(context),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Counts are public. User names and emails are visible only to approved admins.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUserLists(BuildContext context) {
    if (_client.auth.currentUser == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              const Expanded(
                  child: Text(
                      'Sign in as an approved admin to view online/offline user names and emails.')),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _showAdminLogin,
                icon: const Icon(Icons.lock_outline),
                label: const Text('Admin sign-in'),
              ),
            ],
          ),
        ),
      );
    }
    return FutureBuilder<List<_ActivityUser>>(
      future: _usersFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                      'This account is not approved to view user details.'),
                  const SizedBox(height: 8),
                  const Text(
                      'Run supabase/user_analytics.sql in Supabase, then refresh.'),
                  Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                          onPressed: _signOut, child: const Text('Sign out'))),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        final users = snapshot.data!;
        final online = users.where((user) => user.online).toList();
        final offline = users.where((user) => !user.online).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                  child: Text('User lists',
                      style: Theme.of(context).textTheme.titleLarge)),
              TextButton(onPressed: _signOut, child: const Text('Sign out')),
            ]),
            LayoutBuilder(
              builder: (context, constraints) {
                final cards = [
                  _UserListCard(title: 'Online', users: online, online: true),
                  _UserListCard(
                      title: 'Offline', users: offline, online: false),
                ];
                if (constraints.maxWidth < 720) {
                  return Column(
                      children: cards
                          .map((card) => Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: card,
                              ))
                          .toList());
                }
                return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final card in cards)
                        Expanded(
                            child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: card,
                        )),
                    ]);
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildMetricsError(BuildContext context, Object error) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.info_outline, size: 36),
              const SizedBox(height: 12),
              Text(
                'Metrics are not ready. Apply supabase/user_analytics.sql in '
                'the Supabase SQL Editor, then refresh this page.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(error.toString(), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () =>
                    setState(() => _metricsFuture = _loadMetrics()),
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
}

class _UserMetrics {
  const _UserMetrics({
    required this.total,
    required this.active,
    required this.online,
    required this.offline,
  });

  final int total;
  final int active;
  final int online;
  final int offline;
}

class _ActivityUser {
  const _ActivityUser({
    required this.name,
    required this.email,
    required this.lastSeenAt,
    required this.online,
  });

  final String name;
  final String email;
  final DateTime? lastSeenAt;
  final bool online;
}

class _UserListCard extends StatelessWidget {
  const _UserListCard(
      {required this.title, required this.users, required this.online});

  final String title;
  final List<_ActivityUser> users;
  final bool online;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(online ? Icons.circle : Icons.circle_outlined,
                    color: online ? Colors.greenAccent : Colors.blueGrey,
                    size: 13),
                const SizedBox(width: 8),
                Text('$title (${users.length})',
                    style: Theme.of(context).textTheme.titleMedium),
              ]),
              const Divider(height: 24),
              if (users.isEmpty)
                const Text('No users in this list.')
              else
                for (final user in users)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                        child: Text(user.name.isEmpty
                            ? '?'
                            : user.name[0].toUpperCase())),
                    title: Text(user.name),
                    subtitle: Text(user.email),
                    trailing: user.lastSeenAt == null
                        ? const Text('Never seen')
                        : Text(_formatSeen(user.lastSeenAt!)),
                  ),
            ],
          ),
        ),
      );

  String _formatSeen(DateTime time) {
    final elapsed = DateTime.now().toUtc().difference(time.toUtc());
    if (elapsed.inSeconds < 60) return 'Seen just now';
    if (elapsed.inMinutes < 60) return 'Seen ${elapsed.inMinutes}m ago';
    if (elapsed.inHours < 24) return 'Seen ${elapsed.inHours}h ago';
    return 'Seen ${elapsed.inDays}d ago';
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String title;
  final int value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color.withValues(alpha: 0.18), const Color(0xff121b2d)],
          ),
          border: Border.all(color: color.withValues(alpha: 0.34)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x26000000),
              blurRadius: 24,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: color, size: 25),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value.toString(),
                    style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
            ],
          ),
        ),
      );
}
