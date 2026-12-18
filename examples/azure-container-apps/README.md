# Cloudflare OS on Azure Container Apps (POC)

This runs the Classic Workshop in one Azure Container Apps replica. One native `workerd` config runs the router, backend, and gadget sandboxes, and serves the built frontend. Azure Blob Storage backs SQLite Durable Objects, KV, and R2 through workerd's **experimental** cluster mode. The peer listener binds to loopback: this is not multi-replica, highly available, or a supported production deployment. Keep the workerd version pinned until you retest an upgrade.

The POC supports username/password signup, workspaces, and bundled Document, Spreadsheet, and Slides formats. It does not configure model inference, connector Workers, PDF export, Cloudflare Access, or a deployment admin. The image does not include Cloudflare account credentials. Azure ingress allows only the configured tester IPv4 CIDR; each tester still signs in to Workshop. Do not allow the entire internet or run this against production data.

## Build and test locally

From the repo root, with Node and the repo's pinned pnpm version, Docker, and **no** Cloudflare Access frontend override in your local Vite env:

```sh
pnpm install --frozen-lockfile
context="$(mktemp -d)/image"
bash examples/azure-container-apps/stage.sh "$context"
docker build -t cfos-workshop-poc:local "$context"
docker run --rm --name cfos-workshop-local -p 127.0.0.1:8080:8080 \
  -e PUBLIC_BASE_URL=http://localhost:8080 cfos-workshop-poc:local
```

Open <http://localhost:8080>. This run doesn't use Azure, and its state is disposable. In a separate terminal, exercise the same API as the frontend over WebSocket RPC:

```sh
export POC_USERNAME=poc$(date +%s)
export POC_PASSWORD=$(openssl rand -hex 24)
node examples/azure-container-apps/smoke.mjs http://localhost:8080 write
```

The test creates and logs in to a new account, creates a workspace from the Document blueprint (KV and R2), fetches the gadget UI bundle, starts the gadget, and verifies a write to its SQLite state. The build reuses Wrangler's dry-run bundles but does not deploy to Cloudflare. The native config intentionally declares only the POC bindings and mirrors workerd's built-in KV and R2 service wiring. If the Workshop adds required bindings or Durable Object classes, update `config.capnp` and rerun the smoke test.

## Deploy to Azure

Prerequisites: Azure CLI (`az login`, select your subscription), Bicep, permission to create a Container App and ACR registry and assign Azure roles, and the Azure resource providers `Microsoft.App`, `Microsoft.Storage`, `Microsoft.ContainerRegistry`, and `Microsoft.ManagedIdentity` registered. Use a dedicated test resource group. Storage and compute charges apply.

1. Use an existing **Consumption** Container Apps environment and dedicated storage account with shared keys enabled, or create them. The Workshop template does not modify the storage container. If you're reusing the stateful counter sample's account, the Workshop uses its own Blob prefix (`workshop-poc` by default). Never point two separate Workerd clusters at the same prefix.

   ```sh
   rg=<poc-resource-group>
   region=eastus
   environment=<container-apps-environment>
   storage=<unique-storage-account>
   az group create -n "$rg" -l "$region"
   az containerapp env create -g "$rg" -n "$environment" -l "$region"
   az storage account create -g "$rg" -n "$storage" -l "$region" --kind StorageV2 \
     --sku Standard_LRS --allow-blob-public-access false --allow-shared-key-access true \
     --min-tls-version TLS1_2 --https-only true
   az storage container create --account-name "$storage" --name workerd-state --auth-mode key
   ```

2. Create ACR and a pull identity, and publish the image from the build context above. Pick a globally unique registry name and a new image tag for every build.

   ```sh
   registry=<unique-acr-name>
   pull_identity=cfos-workshop-acr-pull
   az acr create -g "$rg" -n "$registry" --sku Basic
   az identity create -g "$rg" -n "$pull_identity"
   registry_id=$(az acr show -n "$registry" --query id -o tsv)
   principal=$(az identity show -g "$rg" -n "$pull_identity" --query principalId -o tsv)
   az role assignment create --assignee-object-id "$principal" \
     --assignee-principal-type ServicePrincipal --role AcrPull --scope "$registry_id"
   az acr login -n "$registry"
   server=$(az acr show -n "$registry" --query loginServer -o tsv)
   image="$server/workshop:poc-1"
   docker buildx build --platform linux/amd64 --provenance=false --push -t "$image" "$context"
   ```

3. Deploy Workshop. Generate the cluster key **once**. Keep the parameters file somewhere secure and reuse it for replacement; don't commit it. The Blob storage account key is supplied as a Container Apps secret, not baked into the image. That key is account-wide, so use a dedicated account even if the Workshop and counter share it.

   ```sh
   app=cfos-workshop-poc
   environment=<existing-container-apps-environment>
   region=<environment-region>
   storage=<dedicated-storage-account>
   tester_cidr=<your-public-ipv4>/32
   umask 077
   params=$(mktemp)
   printf '{"clusterKey":{"value":"%s"}}\n' "$(openssl rand -hex 32)" > "$params"

   deploy_workshop() {
     az deployment group create -g "$rg" -n "$1" \
       --template-file examples/azure-container-apps/main.bicep \
       --parameters @"$params" appName="$app" environmentName="$environment" \
       location="$region" registryServer="$server" pullIdentityName="$pull_identity" \
       image="$image" storageAccountName="$storage" testerCidr="$tester_cidr" \
       --query properties.outputs.url.value -o tsv
   }
   url=$(deploy_workshop workshop-initial)
   curl -fsS "$url/api/version"
   ```

   If image pull fails immediately after assigning `AcrPull`, wait for the role assignment to propagate and retry. A `403` from ingress indicates that the caller may be outside the allowed CIDR. App startup logs: `az containerapp logs show -g "$rg" -n "$app" --tail 50`.

## Verify persistence across replacement

Use a new test account and save the workspace and gadget IDs printed by the smoke script. Then delete **only** the Workshop Container App. Leave the environment, registry, managed identity, storage account, Blob container, prefix, and cluster key unchanged.

```sh
export POC_USERNAME=poc$(date +%s)
export POC_PASSWORD=$(openssl rand -hex 24)
node examples/azure-container-apps/smoke.mjs "$url" write
# Save workspaceId and gadgetId from the JSON output above.
az containerapp delete -g "$rg" -n "$app" --yes
url=$(deploy_workshop workshop-recovery)
node examples/azure-container-apps/smoke.mjs "$url" read <workspaceId> <gadgetId>
unset POC_PASSWORD
```

A successful read proves that a fresh Container App can open the same workspace and read the document the gadget wrote before deletion. This was verified on Azure Container Apps in East US, using workerd `1.20261217.1`, as well as running the write test locally. The smoke test fetches the UI bundle but does not automate browser rendering or editor interactions.

For permanent cleanup, delete the dedicated POC resource group (including the counter, if it shares the group), and remove the local parameters file and any saved credentials. Deleting only the app leaves its Blob state and the other resources intact.
