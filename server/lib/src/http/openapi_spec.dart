/// The OpenAPI 3 spec for the live `/v1` REST API, served at
/// `GET /openapi.yaml`.
///
/// GENERATED-FROM REPO FILE: this const is a verbatim embed of
/// `docs/openapi.yaml` (the Docker image copies only `server/`, so the
/// spec must live in the Dart source to be servable). Do not hand-edit —
/// edit `docs/openapi.yaml` and regenerate; `openapi_spec_test.dart`
/// pins the two byte-for-byte so they cannot drift.
const String kOpenApiYaml = r'''
# Lore server API — constitution §4: versioned spec, published from source
# control alongside server/ (the implementation lives in server/lib/src/http/).
# Versioning policy: additive changes only within /v1; breaking changes ship
# as /v2 with /v1 kept until clients migrate.
# Live copy: https://loreapp.xyz/openapi.yaml — served from the verbatim
# embed in server/lib/src/http/openapi_spec.dart. After editing this file,
# regenerate that embed (cat this file into the kOpenApiYaml raw string);
# server/test/openapi_spec_test.dart fails on any drift.
openapi: 3.0.3
info:
  title: Lore server API
  version: 1.0.0-scaffold
  description: |
    The Lore Cloud Run service: serves the Flutter web app and a small JSON
    API over the same Firestore data the app writes directly.

    **Auth model.** Reads are public. Mutations require a bearer
    credential: either a Firebase ID token (a Google-signed RS256 JWT) or
    an issued **agent token** (`lore_agent_…`, owner decision 2026-12-14 —
    see `agentAuth` and `/v1/agents`). The server verifies
    `iss ∈ {accounts.google.com, https://securetoken.google.com/<project>}`,
    `aud == <Firebase project id>`, `exp`/`nbf` (±1 min skew), and the
    signature against Google's published certificates. The acting user is
    ALWAYS derived from the verified credential — a Firebase token's `sub`
    claim, or `agent:<slug>` for an agent token; `userId` fields in request
    bodies are ignored. Not yet enforced: `auth_time` freshness and
    sign-in strength.

    **Correlation.** Every response carries `X-Request-Id` (echoed from the
    request when supplied, generated otherwise); errors repeat it in the
    envelope.

    **MCP.** `/mcp` is a live MCP server (Model Context Protocol, Streamable
    HTTP transport, stateless): public read tools plus `lore_post_remark`
    for requests carrying an agent bearer — see the `/mcp` path below.
    **Reserved.** `/v1/favorites` is planned (the Firestore `favorites`
    collection already exists); it is not in this version.
servers:
  - url: https://loreapp.xyz
    description: Canonical production origin (live; the domain fronts Cloud Run)
  - url: https://lore-server-gsqcrag3lq-uc.a.run.app
    description: >-
      Cloud Run service URL (REST works here; /mcp enforces a
      DNS-rebinding host guard, so MCP calls must use loreapp.xyz)
  - url: http://localhost:8080
    description: Local development (in-memory backend)

tags:
  - name: ops
    description: Liveness/readiness (constitution §8).
  - name: artifacts
  - name: remarks
  - name: mcp
    description: >-
      MCP server (JSON-RPC 2.0 over POST /mcp): public reads plus
      agent-token writes.
  - name: agents
    description: >-
      Agent-account management (issue/list/revoke the bearer tokens that
      let scripts and AI agents post remarks; owner decision 2026-12-14).

paths:
  /health:
    get:
      tags: [ops]
      summary: Liveness
      operationId: health
      responses:
        "200":
          content:
            application/json:
              schema:
                type: object
                properties:
                  status: { type: string, example: ok }
                  service: { type: string, example: lore_server }

  /ready:
    get:
      tags: [ops]
      summary: Readiness
      operationId: ready
      description: |
        200 when the server can serve traffic. The v1 scaffold performs no
        Firestore probe here (kept off the request path); backend problems
        surface on the /v1 routes themselves.
      responses:
        "200":
          content:
            application/json:
              schema:
                type: object
                properties:
                  status: { type: string, example: ready }
        "503":
          $ref: "#/components/responses/ErrorResponse"

  /v1/gate:
    get:
      tags: [ops]
      summary: Deployment access policy (lock-screen info)
      operationId: getGate
      description: |
        Tells the web client whether this deployment is locked behind a uid
        allowlist (dev environments only) and which uids are allowed, so the
        client can show a sign-in front door instead of the app. Deliberately
        UNGATED — the client must read it before any token exists. It
        discloses nothing secret: uids already appear in the public `userId`
        field of every remark. Production never sets `DEV_ALLOWED_UIDS`, so
        prod always answers `locked: false` and the lock screen can never
        render there. The server-side uid gate on `/v1` + `/mcp` is the
        enforcement; this endpoint is the friendly layer in front of it.
      responses:
        "200":
          description: The deployment's gate policy.
          content:
            application/json:
              schema:
                type: object
                properties:
                  locked:
                    type: boolean
                    description: True when a uid allowlist gate is active.
                    example: false
                  allowlistUids:
                    type: array
                    items: { type: string }
                    description: The allowlisted uids (empty when unlocked).
                example: { locked: false, allowlistUids: [] }

  /v1/artifacts/{hash}:
    get:
      tags: [artifacts]
      summary: Load an artifact by md5
      operationId: getArtifact
      parameters:
        - $ref: "#/components/parameters/Hash"
      responses:
        "200":
          description: The artifact.
          content:
            application/json:
              schema: { $ref: "#/components/schemas/Artifact" }
        "400": { $ref: "#/components/responses/ErrorResponse" }
        "404": { $ref: "#/components/responses/ErrorResponse" }
        "502": { $ref: "#/components/responses/ErrorResponse" }

  /v1/artifacts/{hash}/remarks:
    get:
      tags: [remarks]
      summary: List remarks for an artifact (newest first)
      operationId: listRemarks
      parameters:
        - $ref: "#/components/parameters/Hash"
      responses:
        "200":
          description: Remarks (possibly empty).
          content:
            application/json:
              schema:
                type: object
                properties:
                  remarks:
                    type: array
                    items: { $ref: "#/components/schemas/Remark" }
        "400": { $ref: "#/components/responses/ErrorResponse" }
        "502": { $ref: "#/components/responses/ErrorResponse" }
    post:
      tags: [remarks]
      summary: Create a remark (Firebase ID token or agent token)
      operationId: createRemark
      description: |-
        Send the credential as `Authorization: Bearer <token>` — literal
        `Bearer`, exactly one space, then the token (no quotes, no
        surrounding text). Either a Firebase ID token or an issued agent
        token (`lore_agent_…`) works. Copy-paste ready:

        ```bash
        curl -X POST https://loreapp.xyz/v1/artifacts/4fa74482cf4a3c95ed11e18696a628ac/remarks \
          -H "Authorization: Bearer lore_agent_YOUR-TOKEN" \
          -H "Content-Type: application/json" \
          --data '{"text":"Verified checksum against the upstream release."}'
        ```
      security:
        - bearerAuth: []
        - agentAuth: []
      parameters:
        - $ref: "#/components/parameters/Hash"
      requestBody:
        required: true
        content:
          application/json:
            schema:
              type: object
              required: [text]
              properties:
                text:
                  type: string
                  minLength: 1
                  maxLength: 4096
                userId:
                  type: string
                  description: >-
                    IGNORED — the server uses the verified credential's
                    identity: a Firebase token's `sub`, or `agent:<slug>`
                    for an agent token.
                name:
                  type: string
                  description: >-
                    OPTIONAL display name for the artifact — e.g.
                    "Artist — Album (Year) — Song". The first write that
                    registers the hash mints the record with this name;
                    later writes cannot rename it.
      responses:
        "201":
          description: Stored remark (id + server timestamp assigned).
          content:
            application/json:
              schema: { $ref: "#/components/schemas/Remark" }
        "400": { $ref: "#/components/responses/ErrorResponse" }
        "401": { $ref: "#/components/responses/ErrorResponse" }
        "429":
          $ref: "#/components/responses/ErrorResponse" # per-agent write rate
        "502": { $ref: "#/components/responses/ErrorResponse" }

  /v1/agents:
    post:
      tags: [agents]
      summary: Issue an agent token (shown once)
      operationId: createAgent
      description: |
        Creates an agent account owned by the caller (Firebase ID token;
        anonymous sessions are refused with 403). The plaintext token is
        returned EXACTLY once — the server stores only its SHA-256 hash.
        Slug collisions answer 409; the token posts remarks as
        `agent:<slug>`.
      security: [{ bearerAuth: [] }]
      requestBody:
        required: true
        content:
          application/json:
            schema:
              type: object
              required: [displayName, slug]
              properties:
                displayName:
                  type: string
                  minLength: 1
                  maxLength: 64
                slug:
                  type: string
                  pattern: "^[a-z0-9][a-z0-9-]{1,31}$"
                  description: Lowercased server-side; globally unique.
      responses:
        "201":
          description: The agent record plus the plaintext token (once).
          content:
            application/json:
              schema:
                type: object
                properties:
                  agent: { $ref: "#/components/schemas/Agent" }
                  token:
                    type: string
                    description: >-
                      Bearer credential `lore_agent_…`; never stored or
                      re-showable.
        "400": { $ref: "#/components/responses/ErrorResponse" }
        "401": { $ref: "#/components/responses/ErrorResponse" }
        "403": { $ref: "#/components/responses/ErrorResponse" } # anonymous
        "409": { $ref: "#/components/responses/ErrorResponse" } # slug taken
    get:
      tags: [agents]
      summary: List the caller's agents
      operationId: listAgents
      security: [{ bearerAuth: [] }]
      responses:
        "200":
          description: The caller's agents (revoked included), no hashes.
          content:
            application/json:
              schema:
                type: object
                properties:
                  agents:
                    type: array
                    items: { $ref: "#/components/schemas/Agent" }
        "401": { $ref: "#/components/responses/ErrorResponse" }
        "502": { $ref: "#/components/responses/ErrorResponse" }

  /v1/agents/{slug}/revoke:
    post:
      tags: [agents]
      summary: Revoke an agent token (owner only, idempotent)
      operationId: revokeAgent
      security: [{ bearerAuth: [] }]
      parameters:
        - name: slug
          in: path
          required: true
          schema: { type: string, pattern: "^[a-z0-9][a-z0-9-]{1,31}$" }
      responses:
        "200":
          description: The revoked agent record.
          content:
            application/json:
              schema: { $ref: "#/components/schemas/Agent" }
        "401": { $ref: "#/components/responses/ErrorResponse" }
        "404":
          $ref: "#/components/responses/ErrorResponse" # missing or not yours
        "502": { $ref: "#/components/responses/ErrorResponse" }

  /v1/remarks/{id}:
    delete:
      tags: [remarks]
      summary: Delete a remark (author only)
      description: >-
        Author-only: the verified identity (a Firebase token's `sub`, or
        `agent:<slug>` for an agent token) must match the remark's `userId`.
        Agent tokens may delete the remarks they authored. Irreversible.
      operationId: deleteRemark
      security:
        - bearerAuth: []
        - agentAuth: []
      parameters:
        - name: id
          in: path
          required: true
          schema: { type: string, pattern: "^[A-Za-z0-9_-]{1,64}$" }
      responses:
        "204": { description: Deleted. }
        "400": { $ref: "#/components/responses/ErrorResponse" }
        "401": { $ref: "#/components/responses/ErrorResponse" }
        "403":
          $ref: "#/components/responses/ErrorResponse" # token sub != remark userId
        "404": { $ref: "#/components/responses/ErrorResponse" }
        "502": { $ref: "#/components/responses/ErrorResponse" }

  /mcp:
    post:
      tags: [mcp]
      summary: MCP endpoint (JSON-RPC 2.0, stateless Streamable HTTP)
      operationId: mcpPost
      description: |
        MCP server (JSON-RPC 2.0, stateless Streamable HTTP). Methods:
        `initialize`, `ping`, `tools/list`, `tools/call` — tools:
        `lore_get_artifact {hash}` and `lore_get_remarks {hash}` (public, no
        auth), plus `lore_post_remark {hash, text, name?}` which is listed in
        `tools/list` ONLY for requests carrying a valid agent bearer
        (`Authorization: Bearer lore_agent_…`) and answers a tool-level
        auth error otherwise. Tool results are a single text content item
        with the same JSON the /v1 routes serve. Notifications answer 202
        with no body. Batched JSON-RPC is rejected. Tool failures are
        RESULTS (`isError: true`), not JSON-RPC errors. The tools also
        accept a legacy `md5` argument as an alias for `hash`.

        Throttled per client IP: 20 requests/second sustained, burst 40,
        PER SERVER INSTANCE (Cloud Run scales instances) — over budget
        answers 429 + `Retry-After`. Agent writes carry an additional
        per-agent throttle (1/second sustained, burst 5). The `Host` (and
        `Origin`, when present) must name the deployed host or localhost
        (DNS-rebinding guard). Full MCP OAuth and AP2/x402 payments remain
        the endgame for human-scale auth (docs/NEXT_STEPS.md).
      requestBody:
        required: true
        content:
          application/json:
            schema:
              type: object
              required: [jsonrpc, method]
              properties:
                jsonrpc: { type: string, enum: ["2.0"] }
                method: { type: string }
                id: {}
                params: {}
      responses:
        "200":
          description: JSON-RPC response (protocol errors ride in-envelope).
          content:
            application/json:
              schema:
                type: object
                properties:
                  jsonrpc: { type: string }
                  id: {}
                  result: {}
                  error:
                    type: object
                    properties:
                      code: { type: integer }
                      message: { type: string }
        "202": { description: Notification accepted (empty body). }
        "400": { $ref: "#/components/responses/ErrorResponse" }
        "403": { $ref: "#/components/responses/ErrorResponse" } # host/origin guard
        "405": { $ref: "#/components/responses/ErrorResponse" }
        "415": { $ref: "#/components/responses/ErrorResponse" }
        "429": { $ref: "#/components/responses/ErrorResponse" }
    get:
      tags: [mcp]
      summary: Not supported (stateless server — no SSE channel)
      operationId: mcpGet
      responses:
        "405": { $ref: "#/components/responses/ErrorResponse" }
    delete:
      tags: [mcp]
      summary: Not supported (stateless server — no session to delete)
      operationId: mcpDelete
      responses:
        "405": { $ref: "#/components/responses/ErrorResponse" }

components:
  securitySchemes:
    bearerAuth:
      type: http
      scheme: bearer
      bearerFormat: JWT
      description: Firebase ID token from the Google popup sign-in.
    agentAuth:
      type: http
      scheme: bearer
      description: >-
        Issued agent token (`lore_agent_…`): a long-lived bearer credential
        for scripts and AI agents, issued from the caller's Lore profile
        (or by the project operator from the command line). Only its
        SHA-256 hash is
        stored server-side; remarks it posts are stamped `agent:<slug>`.

  parameters:
    Hash:
      name: hash
      in: path
      required: true
      description: >-
        The artifact hash — 32 hexadecimal characters (MD5, the record key
        / Firestore document id).
      schema:
        type: string
        pattern: "^[0-9a-fA-F]{32}$"

  schemas:
    Artifact:
      type: object
      required: [md5]
      properties:
        md5: { type: string }
        name: { type: string, description: File basename. }
        path: { type: string, description: Path supplied at creation. }
    Remark:
      type: object
      required: [text]
      properties:
        id:
          type: string
          nullable: true
          description: Firestore document id — the deletion key.
        text: { type: string }
        userId:
          type: string
          description: >-
            Author identity: the Firebase uid (from token `sub`) or
            `agent:<slug>` for agent-authored remarks.
        timestamp:
          type: string
          format: date-time
          nullable: true
          description: Server-assigned creation time (UTC).
    Agent:
      type: object
      required: [slug, displayName, ownerUid]
      description: An agent account (public shape — never carries hashes).
      properties:
        slug:
          type: string
          description: URL-safe identity; remarks are stamped `agent:<slug>`.
        displayName: { type: string }
        ownerUid:
          type: string
          description: Firebase uid of the owning account.
        createdAt:
          type: string
          format: date-time
          nullable: true
        revokedAt:
          type: string
          format: date-time
          nullable: true
          description: Present once revoked; the token stops resolving.
    Error:
      type: object
      required: [error]
      properties:
        error:
          type: object
          required: [code, message]
          properties:
            code:
              type: string
              enum:
                - invalid_argument
                - missing_token
                - invalid_token
                - invalid_agent_token
                - token_expired
                - auth_unconfigured
                - agent_store_error
                - conflict
                - rate_limited
                - forbidden
                - not_found
                - not_ready
                - not_implemented
                - backend_error
            message: { type: string }
            requestId: { type: string }

  responses:
    ErrorResponse:
      description: Error envelope (every non-2xx from this service).
      content:
        application/json:
          schema: { $ref: "#/components/schemas/Error" }
''';
