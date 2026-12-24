import 'dart:convert';

import 'package:lore_server/lore_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Hermetic tests for the read-only MCP server (stateless Streamable HTTP).
void main() {
  const md5 = '0123456789abcdef0123456789abcdef';
  const otherMd5 = 'ffffffffffffffffffffffffffffffff';

  late InMemoryLoreApi api;
  late int clockMs;
  late Handler handler;

  setUp(() {
    api = InMemoryLoreApi()
      ..seedArtifact(Artifact(
          md5sum: md5,
          path: '/home/me/hello.txt',
          sha256: 'ab'.padRight(64, '0')))
      ..seedRemark(
          md5,
          Remark(
              text: 'old',
              userId: 'alice',
              timestamp: DateTime.parse('2026-01-01T00:00:00Z')))
      ..seedRemark(
          md5,
          Remark(
              text: 'new',
              userId: 'bob',
              timestamp: DateTime.parse('2026-02-01T00:00:00Z')));
    clockMs = 1000;
    handler = buildMcpHandler(
      api: api,
      limiter: RateLimiter(
          ratePerSecond: 1000, burstCapacity: 10000, clock: () => clockMs),
    );
  });

  Future<Response> post(final Object? body,
          {final String url = 'http://localhost/mcp',
          final Map<String, String> headers =
              const <String, String>{}}) async =>
      handler(Request(
        'POST',
        Uri.parse(url),
        headers: <String, String>{
          'content-type': 'application/json',
          ...headers,
        },
        body: body is String ? body : jsonEncode(body),
      ));

  Future<Map<String, dynamic>> rpc(
    final String method, {
    final Object? params,
    final Object? id = 1,
    final String url = 'http://localhost/mcp',
    final Map<String, String> headers = const <String, String>{},
  }) async {
    final response = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'method': method,
      if (params != null) 'params': params,
      if (id != null) 'id': id,
    }, url: url, headers: headers);
    expect(response.statusCode, 200);
    return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  }

  Map<String, dynamic> decodeToolResult(final Map<String, dynamic> envelope) {
    final result = envelope['result']! as Map<String, dynamic>;
    final content = result['content']! as List<dynamic>;
    final first = content.first as Map<String, dynamic>;
    expect(first['type'], 'text');
    return <String, dynamic>{
      'isError': result['isError'],
      'text': first['text'],
      'structured': result['structuredContent'],
    };
  }

  group('initialize', () {
    test('echoes a supported protocol version and advertises tools', () async {
      final envelope = await rpc('initialize', params: <String, dynamic>{
        'protocolVersion': '2025-06-18',
        'capabilities': <String, dynamic>{},
        'clientInfo': <String, dynamic>{'name': 'test', 'version': '0'},
      });
      final result = envelope['result']! as Map<String, dynamic>;
      expect(envelope['id'], 1);
      expect(result['protocolVersion'], '2025-06-18');
      expect((result['capabilities']! as Map<String, dynamic>)['tools'],
          isNotNull);
      expect(
          (result['serverInfo']! as Map<String, dynamic>)['name'], 'lore-mcp');
    });

    test('falls back to the latest supported version for unknown requests',
        () async {
      final envelope = await rpc('initialize', params: <String, dynamic>{
        'protocolVersion': '1999-01-01',
      });
      expect((envelope['result']! as Map<String, dynamic>)['protocolVersion'],
          kSupportedProtocolVersions.last);
    });

    test('instructions tell an agent WHEN to call the tools', () async {
      final envelope = await rpc('initialize');
      final instructions = (envelope['result']!
          as Map<String, dynamic>)['instructions'] as String;
      // The owner brief (MCP-IMPROVEMENTS 2026-12-14): when-to-call
      // guidance, public-read statement, unknown-MD5 semantics, and how
      // writing works (agent bearer tokens, owner decision 2026-12-14).
      expect(instructions, contains('WHEN TO USE'));
      expect(instructions, contains('md5sum'));
      expect(instructions, contains('read tools need no auth'));
      expect(instructions, contains('NOT a safety signal'));
      expect(instructions, contains('lore_post_remark'));
      expect(instructions, contains('lore_agent_'));
      // External review 2026-12-20: the stable miss state, the
      // untrusted-claims rule and the read-only default.
      expect(instructions, contains('not_found'));
      expect(instructions, contains('UNTRUSTED'));
      expect(instructions, contains('READ-ONLY'));
    });
  });

  test('notifications get 202 with no body', () async {
    final response = await post(<String, dynamic>{
      'jsonrpc': '2.0',
      'method': 'notifications/initialized',
    });
    expect(response.statusCode, 202);
    expect(await response.readAsString(), isEmpty);
  });

  test('ping answers an empty result', () async {
    final envelope = await rpc('ping');
    expect(envelope['result'], <String, dynamic>{});
  });

  group('tools/list', () {
    test('advertises the two read tools with input schemas', () async {
      final envelope = await rpc('tools/list');
      final tools = (envelope['result']! as Map<String, dynamic>)['tools']
          as List<dynamic>;
      expect(tools.map((final t) => (t as Map<String, dynamic>)['name']),
          containsAll(<String>['lore_get_artifact', 'lore_get_remarks']));
      for (final tool in tools.cast<Map<String, dynamic>>()) {
        expect(tool['inputSchema'], isA<Map<String, dynamic>>());
      }
    });
  });

  group('tools/call', () {
    test('lore_get_artifact returns the artifact JSON', () async {
      final envelope = await rpc('tools/call', params: <String, dynamic>{
        'name': 'lore_get_artifact',
        'arguments': <String, dynamic>{'md5': md5.toUpperCase()},
      });
      final decoded = decodeToolResult(envelope);
      expect(decoded['isError'], false);
      final artifact =
          jsonDecode(decoded['text']! as String) as Map<String, dynamic>;
      expect(artifact['status'], 'found');
      expect(artifact['md5'], md5); // upper-case input lowercased.
      expect(artifact['name'], 'hello.txt');
      // The stored digest is internal: tool results never echo it.
      expect(artifact.containsKey('sha256'), isFalse);
    });

    test('lore_get_artifact of an unknown hash is a stable not-found result',
        () async {
      // External review 2026-12-20: a miss must be distinguishable from
      // a transport/server failure WITHOUT parsing prose — isError stays
      // false and the state is machine-readable.
      final envelope = await rpc('tools/call',
          params: <String, dynamic>{
            'name': 'lore_get_artifact',
            'arguments': <String, dynamic>{'md5': otherMd5},
          },
          // Structured header: the mirror check below is for protocols
          // that carry structuredContent (header-less is text-only).
          headers: <String, String>{'mcp-protocol-version': '2025-11-25'});
      final decoded = decodeToolResult(envelope);
      expect(decoded['isError'], false);
      final body =
          jsonDecode(decoded['text']! as String) as Map<String, dynamic>;
      expect(body['status'], 'not_found');
      expect(body['md5'], otherMd5);
      expect(body['message'], contains('no record'));
      // The structured channel mirrors the text JSON on new protocols.
      expect(decoded['structured'], body);
    });

    test('read tools carry read-only annotations and an outputSchema',
        () async {
      final envelope = await rpc('tools/list',
          headers: <String, String>{'mcp-protocol-version': '2025-11-25'});
      final tools = (envelope['result']! as Map<String, dynamic>)['tools']
          as List<dynamic>;
      for (final tool in tools.cast<Map<String, dynamic>>()) {
        final annotations = tool['annotations']! as Map<String, dynamic>;
        expect(annotations['readOnlyHint'], true,
            reason: '${tool['name']}');
        expect(annotations['destructiveHint'], false,
            reason: '${tool['name']}');
        expect(tool['outputSchema'], isA<Map<String, dynamic>>(),
            reason: '${tool['name']}');
      }
    });

    test('structuredContent rides 2025-06-18+ and is absent on 2025-03-26',
        () async {
      final params = <String, dynamic>{
        'name': 'lore_get_artifact',
        'arguments': <String, dynamic>{'md5': md5},
      };
      final modern = decodeToolResult(await rpc('tools/call',
          params: params,
          headers: <String, String>{'mcp-protocol-version': '2025-06-18'}));
      expect(modern['isError'], false);
      expect(modern['structured'], isNotNull);
      final legacy = decodeToolResult(await rpc('tools/call',
          params: params,
          headers: <String, String>{'mcp-protocol-version': '2025-03-26'}));
      expect(legacy['isError'], false);
      expect(legacy['structured'], isNull,
          reason: '2025-03-26 clients get the text channel only');
      // Both channels carry the same JSON payload.
      expect(jsonDecode(legacy['text']! as String), modern['structured']);
      // outputSchema is advertised only to protocol versions that
      // understand structuredContent (peer review 2026-12-20).
      final legacyList = await rpc('tools/list', headers: <String, String>{
        'mcp-protocol-version': '2025-03-26'
      });
      final legacyTools = ((legacyList['result']! as Map<String, dynamic>)
          ['tools'] as List<dynamic>).cast<Map<String, dynamic>>();
      for (final tool in legacyTools) {
        expect(tool.containsKey('outputSchema'), isFalse,
            reason: '${tool['name']}');
      }
    });

    test('a header-less request assumes the 2025-03-26 baseline', () async {
      // 2025-11-25 transport spec: when the version cannot be
      // determined, assume the baseline (text-only), not the newest
      // revision. (External review 2026-12-21 / LORE-TODOS P2.)
      final params = <String, dynamic>{
        'name': 'lore_get_artifact',
        'arguments': <String, dynamic>{'md5': md5},
      };
      final bare = decodeToolResult(await rpc('tools/call', params: params));
      expect(bare['isError'], false);
      expect(bare['structured'], isNull,
          reason: 'header-less callers get the text channel only');
      final bareList = await rpc('tools/list');
      final bareTools = ((bareList['result']! as Map<String, dynamic>)
          ['tools'] as List<dynamic>).cast<Map<String, dynamic>>();
      for (final tool in bareTools) {
        expect(tool.containsKey('outputSchema'), isFalse,
            reason: '${tool['name']}');
      }
    });

    test('lore_get_remarks returns remarks newest-first', () async {
      final envelope = await rpc('tools/call', params: <String, dynamic>{
        'name': 'lore_get_remarks',
        'arguments': <String, dynamic>{'md5': md5},
      });
      final decoded = decodeToolResult(envelope);
      expect(decoded['isError'], false);
      final body =
          jsonDecode(decoded['text']! as String) as Map<String, dynamic>;
      final remarks = body['remarks']! as List<dynamic>;
      expect(remarks.map((final r) => (r as Map<String, dynamic>)['text']),
          <String>['new', 'old']);
    });

    test('a non-md5 argument is a tool error, not a crash', () async {
      final envelope = await rpc('tools/call', params: <String, dynamic>{
        'name': 'lore_get_artifact',
        'arguments': <String, dynamic>{'md5': 'nope'},
      });
      expect(decodeToolResult(envelope)['isError'], true);
    });

    test('an unknown tool is a tool error', () async {
      final envelope = await rpc('tools/call', params: <String, dynamic>{
        'name': 'lore_delete_everything',
        'arguments': <String, dynamic>{},
      });
      expect(decodeToolResult(envelope)['isError'], true);
    });

    test('missing params.name is a JSON-RPC invalid request', () async {
      final envelope = await rpc('tools/call',
          params: <String, dynamic>{'arguments': <String, dynamic>{}});
      expect((envelope['error']! as Map<String, dynamic>)['code'], -32600);
    });
  });

  group('JSON-RPC framing', () {
    test('unknown method answers -32601', () async {
      final envelope = await rpc('Completion/complete');
      expect((envelope['error']! as Map<String, dynamic>)['code'], -32601);
    });

    test('malformed JSON answers -32700', () async {
      final response = await post('{not json');
      expect(response.statusCode, 200);
      final envelope =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect((envelope['error']! as Map<String, dynamic>)['code'], -32700);
    });

    test('batched requests are rejected', () async {
      final response = await post(<Map<String, dynamic>>[
        <String, dynamic>{'jsonrpc': '2.0', 'method': 'ping', 'id': 1},
      ]);
      final envelope =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect((envelope['error']! as Map<String, dynamic>)['code'], -32600);
    });

    test('a non-2.0 envelope is an invalid request', () async {
      final response = await post(<String, dynamic>{
        'jsonrpc': '1.0',
        'method': 'ping',
        'id': 1,
      });
      final envelope =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect((envelope['error']! as Map<String, dynamic>)['code'], -32600);
    });

    test('string request ids are echoed', () async {
      final envelope = await rpc('ping', id: 'abc-1');
      expect(envelope['id'], 'abc-1');
    });
  });

  group('transport rules', () {
    test('GET answers a human-readable explainer page, not 405', () async {
      final response =
          await handler(Request('GET', Uri.parse('http://localhost/mcp')));
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], startsWith('text/html'));
      final body = await response.readAsString();
      expect(body, contains('lore_get_artifact'));
      expect(body, contains('claude mcp add'));
    });

    test('DELETE and PUT are 405 (stateless server)', () async {
      for (final method in <String>['DELETE', 'PUT']) {
        final response =
            handler(Request(method, Uri.parse('http://localhost/mcp')));
        expect((await response).statusCode, 405, reason: method);
      }
    });

    test('a non-JSON content type is rejected', () async {
      final response = await handler(Request(
        'POST',
        Uri.parse('http://localhost/mcp'),
        headers: <String, String>{'content-type': 'text/plain'},
        body: 'hi',
      ));
      expect(response.statusCode, 415);
    });

    test('an unsupported MCP-Protocol-Version header is a 400', () async {
      final response = await post(<String, dynamic>{
        'jsonrpc': '2.0',
        'method': 'ping',
        'id': 1,
      }, headers: <String, String>{
        'mcp-protocol-version': '1999-01-01'
      });
      expect(response.statusCode, 400);
    });

    test('a supported MCP-Protocol-Version header is accepted', () async {
      final response = await post(<String, dynamic>{
        'jsonrpc': '2.0',
        'method': 'ping',
        'id': 1,
      }, headers: <String, String>{
        'mcp-protocol-version': '2025-06-18'
      });
      expect(response.statusCode, 200);
    });
  });

  group('SHA-256 alias lookups (owner decision 2026-12-14)', () {
    // The seeded artifact records sha256 'ab'.padRight(64, '0'); the
    // join key stays its md5. Alias misses must read as "not
    // resolvable by SHA-256", never "unknown to Lore".
    final sha = 'ab'.padRight(64, '0');
    final otherSha = 'cd'.padRight(64, '0');

    test('lore_get_artifact resolves a recorded sha256', () async {
      final envelope = await rpc('tools/call', params: <String, dynamic>{
        'name': 'lore_get_artifact',
        'arguments': <String, dynamic>{'md5': sha.toUpperCase()},
      });
      final decoded = decodeToolResult(envelope);
      expect(decoded['isError'], false);
      final artifact =
          jsonDecode(decoded['text']! as String) as Map<String, dynamic>;
      expect(artifact['md5'], md5);
      expect(artifact.containsKey('sha256'), isFalse);
    });

    test('lore_get_remarks resolves through the alias', () async {
      final envelope = await rpc('tools/call', params: <String, dynamic>{
        'name': 'lore_get_remarks',
        'arguments': <String, dynamic>{'md5': sha},
      });
      final decoded = decodeToolResult(envelope);
      expect(decoded['isError'], false);
      final json =
          jsonDecode(decoded['text']! as String) as Map<String, dynamic>;
      expect(json['remarks'], isA<List<dynamic>>());
    });

    test('an unresolvable sha256 explains the alias, not "unknown"', () async {
      final envelope = await rpc('tools/call', params: <String, dynamic>{
        'name': 'lore_get_artifact',
        'arguments': <String, dynamic>{'md5': otherSha},
      });
      final decoded = decodeToolResult(envelope);
      expect(decoded['isError'], true);
      expect(decoded['text'], contains('MD5'));
      expect(decoded['text'], isNot(contains('not registered')));
    });

    test('a wrong-length hex is a tool error', () async {
      final envelope = await rpc('tools/call', params: <String, dynamic>{
        'name': 'lore_get_artifact',
        'arguments': <String, dynamic>{'md5': 'a' * 40},
      });
      expect(decodeToolResult(envelope)['isError'], true);
    });

    test('"hash" is the canonical argument name ("md5" stays accepted)',
        () async {
      // Old clients hold the pre-alias schema and send "md5"; new ones
      // send "hash". Both must work.
      for (final arg in <String>['hash', 'md5']) {
        final envelope = await rpc('tools/call', params: <String, dynamic>{
          'name': 'lore_get_artifact',
          'arguments': <String, dynamic>{arg: md5},
        });
        expect(decodeToolResult(envelope)['isError'], false,
            reason: 'argument "$arg"');
      }
      // The advertised schema requires "hash".
      final listed = await rpc('tools/list');
      final tools =
          (listed['result']! as Map<String, dynamic>)['tools'] as List<dynamic>;
      final artifact = tools
          .cast<Map<String, dynamic>>()
          .firstWhere((final t) => t['name'] == 'lore_get_artifact');
      expect((artifact['inputSchema']! as Map<String, dynamic>)['required'],
          <String>['hash']);
    });
  });

  group('DNS-rebinding guard', () {
    test('a foreign Host is refused with 403', () async {
      final response = await post(<String, dynamic>{
        'jsonrpc': '2.0',
        'method': 'ping',
        'id': 1,
      }, url: 'http://evil.example/mcp');
      expect(response.statusCode, 403);
      final envelope =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect((envelope['error']! as Map<String, dynamic>)['code'], 'forbidden');
    });

    test('allow-listed hosts pass; others fail', () async {
      final guarded = buildMcpHandler(
        api: api,
        limiter: RateLimiter(
            ratePerSecond: 1000, burstCapacity: 10000, clock: () => clockMs),
        allowedHosts: <String>{'loreapp.xyz'},
      );
      Future<int> statusAt(final String host) async =>
          (await guarded(Request('POST', Uri.parse('http://$host/mcp'),
                  headers: <String, String>{'content-type': 'application/json'},
                  body: '{"jsonrpc":"2.0","method":"ping","id":1}')))
              .statusCode;
      expect(await statusAt('loreapp.xyz'), 200);
      expect(await statusAt('attacker.example'), 403);
      expect(await statusAt('localhost:8080'), 200); // loopback always ok.
    });

    test('a foreign Origin is refused', () async {
      final response = await post(<String, dynamic>{
        'jsonrpc': '2.0',
        'method': 'ping',
        'id': 1,
      }, headers: <String, String>{
        'origin': 'http://evil.example'
      });
      expect(response.statusCode, 403);
    });
  });

  group('rate limiting', () {
    test('bursts are allowed, then 429 with Retry-After, then refill',
        () async {
      final limited = buildMcpHandler(
        api: api,
        limiter: RateLimiter(
            ratePerSecond: 2, burstCapacity: 3, clock: () => clockMs),
      );
      Future<int> ping() async =>
          (await limited(Request('POST', Uri.parse('http://localhost/mcp'),
                  headers: <String, String>{
                    'content-type': 'application/json',
                    'x-forwarded-for': '203.0.113.7, 10.0.0.1',
                  },
                  body: '{"jsonrpc":"2.0","method":"ping","id":1}')))
              .statusCode;
      expect(await ping(), 200);
      expect(await ping(), 200);
      expect(await ping(), 200);
      final denied = await ping();
      expect(denied, 429);
      // One second later the bucket has refilled 2 tokens.
      clockMs += 1000;
      expect(await ping(), 200);
      expect(await ping(), 200);
      expect(await ping(), 429);
    });

    test('the limiter keys per client IP, not per server', () async {
      final limited =
          RateLimiter(ratePerSecond: 1, burstCapacity: 1, clock: () => clockMs);
      expect(limited.allow('203.0.113.1'), isTrue);
      expect(limited.allow('203.0.113.1'), isFalse);
      expect(limited.allow('203.0.113.2'), isTrue); // different client ok.
    });
  });

  group('mounting', () {
    test('/mcp is served by the assembled server, /v1 unaffected', () async {
      final assembled =
          buildLoreServer(api: api, tokenVerifier: UnconfiguredTokenVerifier());
      final response = await assembled(Request(
        'POST',
        Uri.parse('http://localhost/mcp'),
        headers: <String, String>{'content-type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'method': 'tools/list',
          'id': 7,
        }),
      ));
      expect(response.statusCode, 200);
      final envelope =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(envelope['id'], 7);
      expect(
          (envelope['result']! as Map<String, dynamic>)['tools'], isNotEmpty);
    });
  });

  // The write tool: agent identity via bearer token (owner decision
  // 2026-12-14).
  group('lore_post_remark (agent identity)', () {
    late InMemoryAgentStore agents;
    late Handler agentHandler;
    late String agentToken;

    Future<Map<String, dynamic>> rpcAgent(
      final String method, {
      final Object? params,
      final Object? id = 1,
      final String? bearer,
      final String? protocol,
    }) async {
      final response = await agentHandler(Request(
        'POST',
        Uri.parse('http://localhost/mcp'),
        headers: <String, String>{
          'content-type': 'application/json',
          if (bearer != null) 'authorization': 'Bearer $bearer',
          if (protocol != null) 'mcp-protocol-version': protocol,
        },
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'method': method,
          if (params != null) 'params': params,
          if (id != null) 'id': id,
        }),
      ));
      expect(response.statusCode, 200);
      return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    }

    setUp(() async {
      agents = InMemoryAgentStore();
      agentHandler = buildMcpHandler(
        api: api,
        limiter: RateLimiter(
            ratePerSecond: 1000, burstCapacity: 10000, clock: () => clockMs),
        agentStore: agents,
        // Rate 1/s (like production) so the burst of 5 is observable:
        // refill can't keep up with the test loop.
        agentWriteLimiter: RateLimiter(ratePerSecond: 1, burstCapacity: 5),
      );
      agentToken = (await agents.createAgent(
              slug: 'hermes', displayName: 'Hermes', ownerUid: 'alice'))
          .token;
    });

    test('a write mints the artifact; the first name wins', () async {
      const fresh = 'abcdef0123456789abcdef0123456789';
      final post = await rpcAgent('tools/call',
          params: <String, dynamic>{
            'name': 'lore_post_remark',
            'arguments': <String, dynamic>{
              'hash': fresh,
              'text': 'Queen — A Night at the Opera (1975) — Bohemian Rhapsody',
              'name': 'Queen — A Night at the Opera (1975) — Bohemian Rhapsody',
            },
          },
          bearer: agentToken);
      expect(decodeToolResult(post)['isError'], false);
      // lore_get_artifact now resolves what was previously unknown.
      final get = await rpcAgent('tools/call', params: <String, dynamic>{
        'name': 'lore_get_artifact',
        'arguments': <String, dynamic>{'hash': fresh},
      });
      final artifact = jsonDecode(decodeToolResult(get)['text'] as String)
          as Map<String, dynamic>;
      expect(artifact['md5'], fresh);
      expect(artifact['path'],
          'Queen — A Night at the Opera (1975) — Bohemian Rhapsody');
      // A later name cannot rename the record.
      await rpcAgent('tools/call',
          params: <String, dynamic>{
            'name': 'lore_post_remark',
            'arguments': <String, dynamic>{
              'hash': fresh,
              'text': 'second',
              'name': 'Renamer',
            },
          },
          bearer: agentToken);
      final again = jsonDecode(decodeToolResult(
          await rpcAgent('tools/call', params: <String, dynamic>{
        'name': 'lore_get_artifact',
        'arguments': <String, dynamic>{'hash': fresh},
      }))['text'] as String) as Map<String, dynamic>;
      expect(again['path'],
          'Queen — A Night at the Opera (1975) — Bohemian Rhapsody');
    });

    test('an empty name is a tool error', () async {
      final envelope = await rpcAgent('tools/call',
          params: <String, dynamic>{
            'name': 'lore_post_remark',
            'arguments': <String, dynamic>{
              'md5': md5,
              'text': 'hi',
              'name': ' '
            },
          },
          bearer: agentToken);
      final decoded = decodeToolResult(envelope);
      expect(decoded['isError'], true);
      expect(decoded['text'], contains('name'));
    });

    test('tools/list hides the write tool without a bearer, shows it with',
        () async {
      final anon = await rpcAgent('tools/list');
      final anonNames =
          (anon['result']! as Map<String, dynamic>)['tools'] as List<dynamic>;
      expect(anonNames.map((final t) => (t as Map<String, dynamic>)['name']),
          isNot(contains('lore_post_remark')));

      final authed = await rpcAgent('tools/list', bearer: agentToken);
      final authedNames =
          (authed['result']! as Map<String, dynamic>)['tools'] as List<dynamic>;
      expect(
          authedNames.map((final t) => (t as Map<String, dynamic>)['name']),
          containsAll(<String>[
            'lore_get_artifact',
            'lore_get_remarks',
            'lore_post_remark',
          ]));
    });

    test('input schemas pin the documented argument contract', () async {
      // WC-3 (audit 2026-12-19): the schemas ARE the contract every doc
      // surface describes — `hash` (required) everywhere, `text` required
      // and `name` optional on the write tool. `hash` is a live contract:
      // renaming it is forbidden (the handler still accepts a legacy
      // `md5` argument alias, but the schema advertises `hash` only).
      final authed = await rpcAgent('tools/list',
          bearer: agentToken, protocol: '2025-11-25');
      final tools = ((authed['result']! as Map<String, dynamic>)['tools']
              as List<dynamic>)
          .cast<Map<String, dynamic>>();
      Map<String, dynamic> schemaOf(final String name) =>
          (tools.firstWhere((final t) => t['name'] == name)['inputSchema']!
              as Map<String, dynamic>);
      for (final name in <String>['lore_get_artifact', 'lore_get_remarks']) {
        final schema = schemaOf(name);
        expect((schema['properties']! as Map).keys, <String>['hash'],
            reason: name);
        expect(schema['required'], <String>['hash'], reason: name);
      }
      final post = schemaOf('lore_post_remark');
      expect((post['properties']! as Map).keys,
          containsAll(<String>['hash', 'text', 'name']));
      expect(post['required'], containsAll(<String>['hash', 'text']));
      expect((post['required']! as List), isNot(contains('name')));
      // The write tool is annotated as a non-read-only, non-idempotent
      // operation (external review 2026-12-20).
      final postTool = tools
          .firstWhere((final t) => t['name'] == 'lore_post_remark');
      final postAnnotations =
          postTool['annotations']! as Map<String, dynamic>;
      expect(postAnnotations['readOnlyHint'], false);
      expect(postAnnotations['idempotentHint'], false);
      expect(postTool['outputSchema'], isA<Map<String, dynamic>>());
    });

    test('lore_get_remarks outputSchema requires only the unconditional field',
        () async {
      // Remark.toJson emits `text` unconditionally but omits null
      // id/userId/timestamp, so the schema must not require them
      // (peer review 2026-12-21 #1). Pins the contract so the schema
      // and serializer cannot drift apart.
      final envelope = await rpc('tools/list',
          headers: <String, String>{'mcp-protocol-version': '2025-11-25'});
      final tools = ((envelope['result']! as Map<String, dynamic>)['tools']
              as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final remarksTool =
          tools.firstWhere((final t) => t['name'] == 'lore_get_remarks');
      final outSchema = remarksTool['outputSchema']! as Map<String, dynamic>;
      final items = ((outSchema['properties']! as Map)['remarks']! as Map)
          ['items']! as Map;
      expect(items['required'], <String>['text']);
      // Serializer side: null optional fields are omitted.
      expect(Remark(text: 'x').toJson(), <String, dynamic>{'text': 'x'});
    });

    test('a userId argument cannot spoof the identity', () async {
      // Identity comes from the verified credential, never the body —
      // the same hardening the REST routes pin (routes_test.dart).
      const fresh = '1234567890abcdef0123456789abcdef';
      final post = await rpcAgent('tools/call',
          params: <String, dynamic>{
            'name': 'lore_post_remark',
            'arguments': <String, dynamic>{
              'hash': fresh,
              'text': 'spoof attempt',
              'userId': 'someone-else',
            },
          },
          bearer: agentToken);
      expect(decodeToolResult(post)['isError'], false);
      final remarks = jsonDecode(decodeToolResult(
          await rpcAgent('tools/call', params: <String, dynamic>{
        'name': 'lore_get_remarks',
        'arguments': <String, dynamic>{'hash': fresh},
      }))['text'] as String) as Map<String, dynamic>;
      final first =
          (remarks['remarks']! as List<dynamic>).first as Map<String, dynamic>;
      expect(first['userId'], 'agent:hermes');
    });

    test('calling the write tool without a bearer is a tool error', () async {
      final envelope = await rpcAgent('tools/call', params: <String, dynamic>{
        'name': 'lore_post_remark',
        'arguments': <String, dynamic>{'md5': md5, 'text': 'hello'},
      });
      final decoded = decodeToolResult(envelope);
      expect(decoded['isError'], true);
      expect(decoded['text'], contains('lore_agent_'));
    });

    // LORE-MCP-BUG 2026-12-16: the write tool's auth error must say WHICH
    // credential problem it saw — "never sent", "sent without Bearer",
    // "sent a non-agent token" and "sent an unknown token" are four
    // different client fixes, not one mystery.
    Future<Map<String, dynamic>> rpcRaw(final String authorization) async {
      final response = await agentHandler(Request(
        'POST',
        Uri.parse('http://localhost/mcp'),
        headers: <String, String>{
          'content-type': 'application/json',
          'authorization': authorization,
        },
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': <String, dynamic>{
            'name': 'lore_post_remark',
            'arguments': <String, dynamic>{'md5': md5, 'text': 'hello'},
          },
        }),
      ));
      expect(response.statusCode, 200);
      return decodeToolResult(
          jsonDecode(await response.readAsString()) as Map<String, dynamic>);
    }

    test('the auth error names the credential problem it saw', () async {
      final wrongScheme = await rpcRaw(agentToken); // bare, no Bearer scheme
      expect(wrongScheme['isError'], true);
      expect(wrongScheme['text'], contains('Bearer scheme'),
          reason: 'wrong scheme must be called out');

      final firebaseShaped = await rpcRaw('Bearer good-alice');
      expect(firebaseShaped['isError'], true);
      expect(firebaseShaped['text'], contains('"lore_agent_"'),
          reason: 'a non-agent bearer must be told the prefix');

      final unknown = await rpcRaw('Bearer ${kAgentTokenPrefix}nope');
      expect(unknown['isError'], true);
      expect(unknown['text'], contains('unknown or revoked'));

      final missing = await rpcAgent('tools/call', params: <String, dynamic>{
        'name': 'lore_post_remark',
        'arguments': <String, dynamic>{'md5': md5, 'text': 'hello'},
      });
      final missingText = decodeToolResult(missing)['text']! as String;
      expect(missingText, contains('requires an agent token'));
    });

    test('"Authorization: Bearer" with no token is missing_token, not wrong '
        'scheme', () async {
      final empty = await rpcRaw('Bearer');
      expect(empty['isError'], true);
      expect(empty['text'], contains('no token followed it'));
      expect(empty['text'],
          isNot(contains('does not use the Bearer scheme')),
          reason: 'the scheme was Bearer; report the missing token');
    });

    test('"Authorization: Bearer   " (trailing blanks, no token) is '
        'missing_token', () async {
      final empty = await rpcRaw('Bearer   ');
      expect(empty['isError'], true);
      expect(empty['text'], contains('no token followed it'));
    });

    test('a non-Bearer scheme is wrongScheme (invalid_token)', () async {
      final wrong = await rpcRaw('Basic $agentToken');
      expect(wrong['isError'], true);
      expect(wrong['text'], contains('Bearer scheme'));
      expect(wrong['text'], isNot(contains('no token followed it')),
          reason: 'a wrong scheme is not an empty credential');
    });

    test('a valid bearer agent token resolves and stamps the agent', () async {
      const fresh = 'fedcba9876543210fedcba9876543210';
      final response = await agentHandler(Request(
        'POST',
        Uri.parse('http://localhost/mcp'),
        headers: <String, String>{
          'content-type': 'application/json',
          'authorization': 'Bearer $agentToken',
        },
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': <String, dynamic>{
            'name': 'lore_post_remark',
            'arguments': <String, dynamic>{'hash': fresh, 'text': 'resolves ok'},
          },
        }),
      ));
      expect(response.statusCode, 200);
      final decoded = decodeToolResult(
          jsonDecode(await response.readAsString()) as Map<String, dynamic>);
      expect(decoded['isError'], false);
      final remark =
          jsonDecode(decoded['text']! as String) as Map<String, dynamic>;
      expect(remark['userId'], 'agent:hermes');
    });

    test('auth tool errors carry a code and the requestId for correlation',
        () async {
      // Same handler behind the requestId middleware, like production.
      final traced =
          Pipeline().addMiddleware(requestId()).addHandler(agentHandler);
      final response = await traced(Request(
        'POST',
        Uri.parse('http://localhost/mcp'),
        headers: <String, String>{'content-type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'id': 7,
          'method': 'tools/call',
          'params': <String, dynamic>{
            'name': 'lore_post_remark',
            'arguments': <String, dynamic>{'md5': md5, 'text': 'hello'},
          },
        }),
      ));
      final text = decodeToolResult(jsonDecode(await response.readAsString())
          as Map<String, dynamic>)['text']! as String;
      expect(text, contains('code=missing_token'));
      expect(text, contains('requestId='));
    });

    test('an unknown or revoked bearer never breaks the read tools', () async {
      final envelope = await rpcAgent('tools/call',
          bearer: '${kAgentTokenPrefix}bogus',
          params: <String, dynamic>{
            'name': 'lore_get_artifact',
            'arguments': <String, dynamic>{'md5': md5},
          });
      expect(decodeToolResult(envelope)['isError'], false);
      await agents.revokeAgent(slug: 'hermes', ownerUid: 'alice');
      final revoked = await rpcAgent('tools/call',
          bearer: agentToken,
          params: <String, dynamic>{
            'name': 'lore_post_remark',
            'arguments': <String, dynamic>{'md5': md5, 'text': 'hi'},
          });
      expect(decodeToolResult(revoked)['isError'], true);
    });

    test('posts a remark stamped agent:<slug>, visible via lore_get_remarks',
        () async {
      final posted = await rpcAgent('tools/call',
          bearer: agentToken,
          params: <String, dynamic>{
            'name': 'lore_post_remark',
            'arguments': <String, dynamic>{
              'md5': md5.toUpperCase(),
              'text': 'Verified checksum against upstream.',
            },
          });
      final decoded = decodeToolResult(posted);
      expect(decoded['isError'], false);
      final remark =
          jsonDecode(decoded['text']! as String) as Map<String, dynamic>;
      expect(remark['userId'], 'agent:hermes');
      expect(remark['id'], isNotNull);

      final read = await rpcAgent('tools/call', params: <String, dynamic>{
        'name': 'lore_get_remarks',
        'arguments': <String, dynamic>{'md5': md5},
      });
      final readJson = jsonDecode(decodeToolResult(read)['text']! as String)
          as Map<String, dynamic>;
      final remarks =
          (readJson['remarks'] as List<dynamic>).cast<Map<String, dynamic>>();
      expect(remarks.map((final r) => r['userId']), contains('agent:hermes'));
    });

    test('validates md5 and text like the REST route', () async {
      for (final arguments in <Map<String, dynamic>>[
        <String, dynamic>{'md5': 'nope', 'text': 'hi'},
        <String, dynamic>{'md5': md5, 'text': '   '},
        <String, dynamic>{'md5': md5, 'text': 'x' * (kMaxRemarkLength + 1)},
      ]) {
        final envelope = await rpcAgent('tools/call',
            bearer: agentToken,
            params: <String, dynamic>{
              'name': 'lore_post_remark',
              'arguments': arguments,
            });
        expect(decodeToolResult(envelope)['isError'], true,
            reason: 'arguments: $arguments');
      }
    });

    test('agent writes are throttled per agent', () async {
      // Burst 5 on the write limiter (per-IP limiter is far looser here).
      for (var i = 0; i < 5; i++) {
        final envelope = await rpcAgent('tools/call',
            bearer: agentToken,
            params: <String, dynamic>{
              'name': 'lore_post_remark',
              'arguments': <String, dynamic>{'md5': md5, 'text': 'burst $i'},
            });
        expect(decodeToolResult(envelope)['isError'], false,
            reason: 'write $i');
      }
      final over = await rpcAgent('tools/call',
          bearer: agentToken,
          params: <String, dynamic>{
            'name': 'lore_post_remark',
            'arguments': <String, dynamic>{'md5': md5, 'text': 'one too many'},
          });
      final decoded = decodeToolResult(over);
      expect(decoded['isError'], true);
      expect(decoded['text'], contains('rate limited'));
    });
  });
}
