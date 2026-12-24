// Local end-to-end smoke harness (audit WC-6, 2026-12-19): boots the
// FULL server stack in-process against the in-memory backend with a
// throwaway agent token — no Firestore, no production traffic, no
// credentials. Prints the token and a READY line, then serves until
// killed. Drive it with curl (see docs/music-import.md for the header
// trap: literal `Bearer`, exactly one space).
//
// Run:  cd server && dart run tool/local_smoke.dart [port]
import 'package:lore_server/lore_server.dart';

Future<void> main(final List<String> args) async {
  final port = args.isNotEmpty ? int.parse(args.first) : 8080;
  final agents = InMemoryAgentStore();
  final issued = await agents.createAgent(
      slug: 'smoke', displayName: 'Smoke', ownerUid: 'local-smoke');
  // No handle kept: the delayed future below holds the process open, and
  // the harness is stopped by killing it (localhost-only smoke).
  await serveLoreServer(
      handler: buildLoreServer(
        api: InMemoryLoreApi(),
        tokenVerifier: UnconfiguredTokenVerifier(),
        agentStore: agents,
      ),
      port: port);
  // ignore: avoid_print — this tool's output IS its interface.
  print('TOKEN=${issued.token}');
  print('READY http://localhost:$port (in-memory backend, throwaway agent '
      '"smoke"; Ctrl-C or kill to stop)');
  // Keep the process alive until signalled.
  await Future<void>.delayed(const Duration(days: 1));
}
