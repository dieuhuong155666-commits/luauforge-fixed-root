# ============================================================================
# Stage 1/2: RealOpVM builder (experimental, opt-in engine).
# Isolated into its own stage so build-essential/cmake/git and the full Luau
# source checkout (~hundreds of MB) never end up in the final image - only
# the one compiled `ib3dump` binary does. This is the single biggest lever
# on image size / Render pull & cold-start time for this project right now.
# ============================================================================
FROM ubuntu:24.04 AS realvm-builder
ARG ENABLE_REALVM=1
ARG LUAU_TAG=0.661
ENV DEBIAN_FRONTEND=noninteractive
WORKDIR /build
COPY tools/ib3dump /build/tools/ib3dump
RUN if [ "$ENABLE_REALVM" = "1" ]; then \
      apt-get update \
      && apt-get install -y --no-install-recommends build-essential cmake git ca-certificates \
      && rm -rf /var/lib/apt/lists/* \
      && git clone --depth 1 --branch "$LUAU_TAG" https://github.com/luau-lang/luau.git /opt/luau \
      && cmake -S /opt/luau -B /opt/luau/build -DCMAKE_BUILD_TYPE=Release \
           -DLUAU_BUILD_CLI=OFF -DLUAU_BUILD_TESTS=OFF \
      && cmake --build /opt/luau/build --target Luau.Compiler Luau.VM Luau.Ast -j"$(nproc)" \
      && g++ -std=c++17 -O2 -static-libstdc++ -static-libgcc \
           -I/opt/luau/Compiler/include -I/opt/luau/Ast/include \
           -I/opt/luau/VM/include -I/opt/luau/VM/src \
           /build/tools/ib3dump/dump.cpp \
           -L/opt/luau/build -lLuau.Compiler -lLuau.Ast -lLuau.VM \
           -o /build/tools/ib3dump/ib3dump \
      && echo "ib3dump built OK against Luau $LUAU_TAG"; \
    else \
      mkdir -p /build/tools/ib3dump \
      && printf '#!/bin/sh\\necho "RealOpVM disabled at build time (ENABLE_REALVM=0)" >&2\\nexit 127\\n' \
           > /build/tools/ib3dump/ib3dump \
      && chmod +x /build/tools/ib3dump/ib3dump; \
    fi

# ============================================================================
# Stage 2/2: the actual runtime image - same base/deps as before this change.
# ============================================================================
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive \
    TZ=UTC \
    PYTHONUNBUFFERED=1 \
    LUAUFORGE_WATERMARK="LuauForge" \
    LUA_PATH="/app/src/?.lua;/app/src/?/init.lua;/app/?.lua;;" \
    LUAUFORGE_MAX_BODY=4194304 \
    LUAUFORGE_MAX_OUTPUT=33554432 \
    LUAUFORGE_JOB_TIMEOUT=300 \
RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 lua5.1 ca-certificates tzdata \
 && ln -fs /usr/share/zoneinfo/UTC /etc/localtime \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY . /app
RUN test -f /app/src/config.lua \
 && test -f /app/src/prometheus.lua \
 && test -f /app/src/prometheus/luau_preprocessor.lua \
 && test -f /app/src/prometheus/backend/vm_emit.lua \
 && test -f /app/src/prometheus/backend/roblox_at.lua \
 && test -f /app/scripts/docker-smoke-test.lua \
 && test -f /app/scripts/roblox-mock-flygui-smoke.lua \
 && test -f /app/scripts/roblox-at-runtime-mock.lua \
 && test -f /app/scripts/roblox-mock-flygui-no-at-smoke.lua \
 && test -f /app/scripts/large-vm-fallback-smoke.lua \
 && test -f /app/scripts/roblox-mock-flygui-realtime-smoke.lua \
 && test -f /app/api/server.py \
 && test -f /app/api/obfuscate.lua \
 && test -f /app/scripts/api-default-runner-smoke.py \
 && test -f /app/scripts/validate-project.py \
 && test -f /app/scripts/verify-roblox-at-hook.py \
 && test -f /app/scripts/check-lua-syntax.sh \
 && test -f /app/render.yaml \
 && python3 -m compileall -q /app/api /app/scripts \
 && python3 /app/scripts/validate-project.py \
 && bash /app/scripts/check-lua-syntax.sh \
 && python3 /app/scripts/verify-v145-hotpath.py \
 && python3 /app/scripts/verify-v152-integration.py \
 && python3 /app/scripts/verify-v153-at-default.py \
 && python3 /app/scripts/verify-roblox-at-hook.py \
 && python3 /app/scripts/api-routing-smoke.py \
 && python3 /app/scripts/api-default-runner-smoke.py \
 && lua5.1 -e 'package.path="/app/src/?.lua;/app/src/?/init.lua;"..package.path; assert(loadfile("/app/src/config.lua"))(); require("prometheus.luau_preprocessor"); require("prometheus.backend.encode"); require("prometheus.backend.vm_emit"); print("modules-ok")' \
 && lua5.1 /app/tests/lua51-random-range.lua \
 && lua5.1 /app/tests/number-literal-roundtrip.lua \
 && lua5.1 /app/tests/luau-regression-extensions.lua \
 && lua5.1 /app/tests/string-decoder-roundtrip.lua \
 && lua5.1 /app/scripts/audit-handlers.lua \
 && LUAUFORGE_COMPILE_ONLY=1 lua5.1 /app/scripts/roblox-mock-luau-semantics.lua \
 && lua5.1 /app/scripts/run-luau-project-regressions.lua \
 && lua5.1 /app/scripts/roblox-mock-api-trampoline.lua \
 && lua5.1 /app/scripts/docker-smoke-test.lua \
 && lua5.1 /app/scripts/roblox-at-runtime-mock.lua \
 && lua5.1 /app/scripts/roblox-mock-flygui-smoke.lua \
 && lua5.1 /app/scripts/roblox-mock-flygui-no-at-smoke.lua \
 && lua5.1 /app/scripts/large-vm-fallback-smoke.lua \
 && lua5.1 /app/scripts/roblox-mock-flygui-realtime-smoke.lua
# Only the compiled binary crosses the stage boundary - not build-essential,
# not cmake, not git, not the Luau source tree or its build artifacts.
COPY --from=realvm-builder /build/tools/ib3dump/ib3dump /app/tools/ib3dump/ib3dump

# Run as non-root: this process only ever reads its own source tree and
# writes to tempfile.TemporaryDirectory() (which defaults to /tmp, writable
# by any user), so it never needs root.
RUN useradd -r -u 10001 -g root luauforge \
 && chown -R luauforge:root /app \
 && chmod -R g=u /app
USER luauforge

# Matches the server's own /ready route (see api/server.py). Render (and any
# other orchestrator) can use this to know when a freshly-started or
# mid-deploy container is actually able to serve requests, instead of
# routing traffic to it immediately on process start.
HEALTHCHECK --interval=15s --timeout=5s --start-period=10s --retries=3 \
  CMD python3 -c "import urllib.request,sys,os; urllib.request.urlopen('http://127.0.0.1:' + os.environ.get('PORT','10000') + '/ready', timeout=4).read(); sys.exit(0)" || exit 1

EXPOSE 10000
CMD ["python3","/app/api/server.py"]
