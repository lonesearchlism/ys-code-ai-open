# Docker 部署指南

## 技术栈

| 层 | 技术 | 版本 |
|---|---|---|
| Backend | Spring Boot / Java | 3.3.3 / 21 |
| Frontend | Vue + Vite | 3.4 / 5.4 |
| DB | MySQL | 8.0 |
| Cache | Redis | 7 |
| Backend runtime | eclipse-temurin JRE Alpine | 21 |
| Frontend runtime | nginx Alpine | latest stable |

## 文件一览

```
ys-code-ai-open/
├── .dockerignore
└── docker/
    ├── Dockerfile.backend       # 多阶段：Maven build → JRE 21 Alpine
    ├── Dockerfile.frontend      # 多阶段：Node 20 Alpine → Nginx Alpine
    ├── nginx.conf               # SPA fallback + /api/ 反代后端
    ├── docker-compose.dev.yml   # 方案C：mysql + redis + backend
    ├── docker-compose.prod.yml  # 方案A：mysql + redis + backend + frontend
    ├── .env.dev.example
    └── .env.prod.example
```

---

## 方案C — 开发环境

前端继续本地 `npm run dev`，只用 Docker 跑依赖服务（MySQL + Redis）和后端。

```bash
# 1. 准备 env 文件（compose 自动加载同目录的 .env）
cp docker/.env.dev.example docker/.env
# 编辑 docker/.env，修改密码

# 2. 启动（首次构建 backend 镜像约 3-5 分钟）
nerdctl compose -f docker/docker-compose.dev.yml up -d

# 3. 前端本地运行
cd ys-vue-open && npm run dev
```

**服务地址：**

| 服务 | 地址 |
|---|---|
| Backend API | http://localhost:8910/yscode-open |
| Knife4j 文档 | http://localhost:8910/yscode-open/doc.html |
| Druid 监控 | http://localhost:8910/yscode-open/druid/ |
| MySQL | localhost:3306 |
| Redis | localhost:6379 |

---

## 方案A — 生产环境

前后端全部容器化，Nginx 统一入口。

```bash
# 1. 准备 env 文件
cp docker/.env.prod.example docker/.env.prod
# 编辑 docker/.env.prod，设置强密码

# 2. 构建并启动（首次约 5-8 分钟）
nerdctl compose -f docker/docker-compose.prod.yml --env-file docker/.env.prod up -d

# frontend 不等待 backend 就绪，Nginx 先起来，API 请求失败返回 502
```

**服务地址：**

| 服务 | 地址 |
|---|---|
| 前端 | http://localhost:80 |
| API（经 Nginx 代理） | http://localhost/api/... |
| MySQL / Redis / Backend | 仅容器内网，不暴露宿主机端口 |

---

## 常用调试命令

```bash
# 查看所有服务状态
nerdctl compose -f docker/docker-compose.dev.yml ps

# 实时查看日志（所有服务）
nerdctl compose -f docker/docker-compose.dev.yml logs -f

# 只看 backend 日志
nerdctl compose -f docker/docker-compose.dev.yml logs -f backend

# 进入 MySQL 容器
nerdctl exec -it ys-mysql-dev mysql -u root -p

# 进入 Redis 容器
nerdctl exec -it ys-redis-dev redis-cli

# 代码变更后重建 backend
nerdctl compose -f docker/docker-compose.dev.yml build backend
nerdctl compose -f docker/docker-compose.dev.yml up -d backend

# 停止并删除容器（保留 volume 数据）
nerdctl compose -f docker/docker-compose.dev.yml down

# 停止并清除数据 volume（重置数据库）
nerdctl compose -f docker/docker-compose.dev.yml down -v
```

---

## 构建验证

```bash
# 单独验证 backend 镜像
nerdctl build -f docker/Dockerfile.backend -t ys-backend:test .

# 单独验证 frontend 镜像
nerdctl build -f docker/Dockerfile.frontend -t ys-frontend:test .
nerdctl run --rm -p 8080:80 ys-frontend:test
# 访问 http://localhost:8080

# 端到端开发环境验证
nerdctl compose -f docker/docker-compose.dev.yml up -d
nerdctl compose -f docker/docker-compose.dev.yml ps
# 等待 backend healthy（约 90s）后：
curl http://localhost:8910/yscode-open/doc.html
```

---

## 镜像大小估算

| 镜像 | 估算大小 |
|---|---|
| ys-backend | ~180–220 MB |
| ys-frontend | ~25–40 MB |
| mysql:8.0 | ~530 MB |
| redis:7-alpine | ~30 MB |
