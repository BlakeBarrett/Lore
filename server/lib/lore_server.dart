/// Lore's Cloud Run server: web-app hosting + /v1 REST API.
///
/// Assembly root for tests and `bin/server.dart`:
///
/// * [buildLoreServer] wires request-id → logging → routes → static SPA.
/// * [LoreApi] is the data seam ([InMemoryLoreApi] for dev/tests,
///   `FirestoreLoreApi` for production).
/// * [TokenVerifier] is the auth seam ([FirebaseIdTokenVerifier] in
///   production, fakes in tests — no network required anywhere).
library;

export 'src/api/agent_store.dart'
    show
        AgentStore,
        AgentAccount,
        AgentStoreException,
        IssuedAgentToken,
        InMemoryAgentStore,
        FirestoreAgentStore,
        kAgentTokenPrefix,
        kAgentSlugPattern,
        generateAgentToken,
        hashAgentToken,
        looksLikeAgentToken,
        validateAgentInput;
export 'src/api/firestore_lore_api.dart' show FirestoreLoreApi;
export 'src/api/in_memory_lore_api.dart' show InMemoryLoreApi;
export 'src/api/lore_api.dart' show LoreApi, LoreApiException;
export 'src/auth/auth_middleware.dart'
    show
        requireAuth,
        requireAllowedUid,
        requireWriter,
        verifiedTokenOf,
        writerIdentityOf,
        writerIdentityContextKey,
        WriterIdentity,
        WriterKind;
export 'src/auth/firebase_id_token_verifier.dart' show FirebaseIdTokenVerifier;
export 'src/auth/signing_key_source.dart'
    show
        SigningKeySource,
        GoogleCertificateKeySource,
        rsaPublicKeyFromX509Pem,
        rsaPublicKeyFromDer;
export 'src/auth/token_verifier.dart'
    show TokenVerifier, VerifiedToken, AuthException, UnconfiguredTokenVerifier;
export 'src/config.dart' show ServerConfig;
export 'src/http/app.dart' show buildLoreServer, serveLoreServer;
export 'src/http/errors.dart'
    show
        errorResponse,
        jsonResponse,
        requestIdContextKey,
        verifiedTokenContextKey;
export 'src/http/middleware.dart'
    show requestId, requestLogger, requestIdHeader;
export 'src/http/lore_i18n.dart'
    show
        negotiateLocale,
        kSupportedLocales,
        kRtlLocales,
        kBrandCss,
        messagesFor,
        pitchFor,
        landingHtmlFor,
        landingPageHtmlFor,
        docsHtmlFor,
        llmsTxtFor,
        mcpExplainerHtmlFor;
export 'src/http/lore_i18n_messages.dart' show loreMessages;
export 'src/http/openapi_spec.dart' show kOpenApiYaml;
export 'src/http/public_surface.dart'
    show
        landingPage,
        docsPage,
        llmsTxt,
        mcpWellKnown,
        openApiYaml,
        privacyPage,
        securityTxt,
        localeOf,
        kPublicOrigin,
        kTagline,
        kPitch,
        kExampleMd5;
export 'src/mcp/mcp_handler.dart'
    show
        buildMcpHandler,
        kMaxRemarkLength,
        kSupportedProtocolVersions,
        kServerInstructions,
        AgentAuthFailure;
export 'src/mcp/rate_limiter.dart' show RateLimiter;
export 'src/models.dart'
    show Artifact, Remark, LoreHash, HashFormat, kHashAliasMiss;
