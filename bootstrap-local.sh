#!/usr/bin/env bash
# =============================================================================
# bootstrap-local.sh
# 在本地 Rancher Desktop k3s 上一键部署完整 GitOps 栈
# 前提: Rancher Desktop 已启动，kubectl 指向 rancher-desktop context
# 用法:
#   export GITHUB_USER=your-github-username
#   export GITHUB_PAT=ghp_yourtoken
#   export DB_PASSWORD=yourpassword
#   chmod +x bootstrap-local.sh && ./bootstrap-local.sh
# =============================================================================
set -euo pipefail

GREEN='\033[0;32m'; BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'
info() { echo -e "${BLUE}[INFO]${NC} $*"; }
ok()   { echo -e "${GREEN}[OK]${NC}   $*"; }
die()  { echo -e "\033[0;31m[ERROR]${NC} $*" >&2; exit 1; }

# ── 配置 — 通过环境变量传入，避免硬编码敏感信息 ──────────────────────────────
GITHUB_USER="${GITHUB_USER:?Set GITHUB_USER before running}"
GITHUB_PAT="${GITHUB_PAT:?Set GITHUB_PAT before running}"
MANIFESTS_REPO="https://github.com/your-org/ys-code-ai-manifests"

DB_USERNAME="${DB_USERNAME:-ysapp}"
DB_PASSWORD="${DB_PASSWORD:?Set DB_PASSWORD before running}"
DB_ROOT_PASSWORD="${DB_ROOT_PASSWORD:-${DB_PASSWORD}}"
REDIS_PASSWORD="${REDIS_PASSWORD:-}"   # 本地留空即可

# ── 1. 确认 context ───────────────────────────────────────────────────────────
info "当前 kubectl context:"
kubectl config current-context
kubectl get nodes

# ── 2. 创建 namespace ─────────────────────────────────────────────────────────
for ns in argocd dev staging; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
  ok "namespace: $ns"
done

# ── 3. 创建 GHCR image pull secret ───────────────────────────────────────────
for ns in dev staging; do
  kubectl create secret docker-registry ghcr-secret \
    --docker-server=ghcr.io \
    --docker-username="$GITHUB_USER" \
    --docker-password="$GITHUB_PAT" \
    --namespace="$ns" \
    --dry-run=client -o yaml | kubectl apply -f -
  ok "ghcr-secret → namespace: $ns"
done

# ── 4. 创建 backend secret (DB + Redis 密码) ──────────────────────────────────
for ns in dev staging; do
  kubectl create secret generic ys-backend-secret \
    --from-literal=db-username="$DB_USERNAME" \
    --from-literal=db-password="$DB_PASSWORD" \
    --from-literal=redis-password="$REDIS_PASSWORD" \
    --namespace="$ns" \
    --dry-run=client -o yaml | kubectl apply -f -
  ok "ys-backend-secret → namespace: $ns"
done

# ── 5. 安装 Argo CD ───────────────────────────────────────────────────────────
info "安装 Argo CD..."
kubectl apply -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

info "等待 Argo CD 就绪 (最长 5 分钟)..."
kubectl wait --for=condition=Ready pods \
  --all -n argocd --timeout=300s
ok "Argo CD 已就绪"

# ── 6. 获取 Argo CD 初始密码 ──────────────────────────────────────────────────
ARGOCD_PASSWORD=$(kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d)
echo ""
echo -e "${BOLD}Argo CD 访问信息:${NC}"
echo "  URL:      https://localhost:8080"
echo "  Username: admin"
echo "  Password: $ARGOCD_PASSWORD"
echo ""

# ── 7. 应用 Argo CD Application manifests (dev + staging) ────────────────────
info "注册应用到 Argo CD..."
kubectl apply -f deploy/argocd/app-backend-dev.yaml
kubectl apply -f deploy/argocd/app-frontend-dev.yaml
kubectl apply -f deploy/argocd/app-backend-staging.yaml
kubectl apply -f deploy/argocd/app-frontend-staging.yaml
ok "dev + staging 环境应用已注册"

# NOTE: dev namespace 中的 MySQL / Redis 需要单独部署（不在此脚本范围内）。
# 建议通过 Helm 或 kubectl apply 部署社区 chart，否则 backend 会 CrashLoop。

# ── 8. 开启 Argo CD UI (后台运行，脚本退出时自动清理) ─────────────────────────
info "开启 Argo CD UI (后台运行)..."
kubectl port-forward svc/argocd-server -n argocd 8080:443 &
PF_PID=$!
trap 'kill $PF_PID 2>/dev/null || true' EXIT
sleep 2
open https://localhost:8080 2>/dev/null || true

# ── 9. 添加本地 hosts 记录 (dev ingress 域名) ────────────────────────────────
if ! grep -q "ys.localhost" /etc/hosts; then
  echo "127.0.0.1  ys.localhost" | sudo tee -a /etc/hosts
  ok "已添加 ys.localhost → 127.0.0.1"
fi

echo ""
echo -e "${BOLD}═══════════════════════════════════════════════${NC}"
echo -e "${BOLD}  本地 GitOps 环境启动完成！${NC}"
echo -e "${BOLD}═══════════════════════════════════════════════${NC}"
echo ""
echo "  Argo CD UI:  https://localhost:8080"
echo "  前端应用:    http://ys.localhost"
echo "  后端 API:    http://ys.localhost/api/"
echo "  Swagger:     http://ys.localhost/api/doc.html"
echo ""
echo "常用命令:"
echo "  kubectl get pods -n dev"
echo "  kubectl logs -n dev deploy/ys-backend -f"
echo "  kubectl get application -n argocd"
echo ""
echo "促进到 staging (手动更新 tag):"
echo "  # 编辑 deploy/helm/backend/values-staging.yaml"
echo "  # 修改 tag 为目标 SHA，commit & push"
echo "  # Argo CD 自动同步"
echo ""
echo -e "${BOLD}注意：${NC} Argo CD port-forward (PID $PF_PID) 在本脚本退出时停止。"
echo "  后续访问请手动运行: kubectl port-forward svc/argocd-server -n argocd 8080:443"

# Keep port-forward alive until user presses Ctrl-C
wait $PF_PID 2>/dev/null || true
