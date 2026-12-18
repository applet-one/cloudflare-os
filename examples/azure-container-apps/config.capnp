using W = import "/workerd/workerd.capnp";

const config :W.Config = (
  sockets = [(name = "http", address = "*:8080", http = (), service = "router")],
  services = [
    (name = "router", worker = (
      modules = [(name = "index.js", esModule = embed "router/index.js")],
      compatibilityDate = "2026-09-04",
      bindings = [
        (name = "WORKSHOP_BACKEND", service = "workshop"),
        (name = "ASSETS", service = (name = "assets", entrypoint = "AssetWorker")),
      ],
    )),
    (name = "assets", assets = (
      path = "/app/assets",
      config = "{\"not_found_handling\":\"single-page-application\"}",
      compatibilityDate = "2026-09-04",
    )),
    (name = "workshop", worker = (
      modules = [
        (name = "server.js", esModule = embed "backend/server.js"),
        # BACKEND_TEXT_MODULES
      ],
      compatibilityDate = "2026-09-04",
      compatibilityFlags = ["allow_irrevocable_stub_storage", "global_fetch_strictly_public", "nodejs_compat"],
      durableObjectStorage = (localDisk = "do-storage"),
      durableObjectNamespaces = [
        (className = "UserDurableObject", uniqueKey = "workshop-user", enableSql = true),
        (className = "OverseerDurableObject", uniqueKey = "workshop-overseer", enableSql = true),
        (className = "AdminSettings", uniqueKey = "workshop-admin-settings", enableSql = true),
        (className = "PendingLogin", uniqueKey = "workshop-pending-login", enableSql = true),
        (className = "UserDirectoryDurableObject", uniqueKey = "workshop-user-directory", enableSql = true),
        (className = "AdminAuditDurableObject", uniqueKey = "workshop-admin-audit", enableSql = true),
        (className = "FeedbackReportsDurableObject", uniqueKey = "workshop-feedback", enableSql = true),
      ],
      bindings = [
        (name = "PUBLIC_BASE_URL", fromEnvironment = "PUBLIC_BASE_URL"),
        (name = "LOADER", workerLoader = ()),
        (name = "BLUEPRINTS", kvNamespace = (name = "kv", props = (json = "{\"namespace\":\"blueprints\"}"))),
        (name = "AVATARS", kvNamespace = (name = "kv", props = (json = "{\"namespace\":\"avatars\"}"))),
        (name = "BLUEPRINT_CONTENT", r2Bucket = (name = "r2", props = (json = "{\"bucket\":\"blueprint-content\"}"))),
        (name = "FEEDBACK_IMAGES", r2Bucket = (name = "r2", props = (json = "{\"bucket\":\"feedback-images\"}"))),
      ],
    )),
    (name = "do-storage", disk = (path = "/data/do", writable = true)),
    (name = "kv-cache", disk = (path = "/data/kv-cache", writable = true)),
    (name = "kv-blobs", bucket = (path = "kv", localDisk = "do-storage")),
    (name = "r2-blobs", bucket = (path = "r2", localDisk = "do-storage")),
    (name = "kv", worker = (
      modules = [(name = "kv.js", bundled = "/workerd/kv.js")],
      compatibilityDate = "2026-01-01",
      durableObjectStorage = (localDisk = "do-storage"),
      durableObjectNamespaces = [(className = "KVNamespace", uniqueKey = "workshop-kv", enableSql = true)],
      bindings = [
        (name = "SHARD", durableObjectNamespace = "KVNamespace"),
        (name = "BLOBS", service = "kv-blobs"),
        (name = "BLOB_CACHE", service = "kv-cache"),
        (name = "CLUSTERED", json = "true"),
      ],
    )),
    (name = "r2", worker = (
      modules = [(name = "r2.js", bundled = "/workerd/r2.js")],
      compatibilityDate = "2026-01-01",
      bindings = [(name = "BLOBS", service = "r2-blobs")],
    )),
  ],
);
