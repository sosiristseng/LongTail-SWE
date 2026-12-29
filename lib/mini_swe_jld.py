"""MiniSweAgent subclass that installs and pre-warms JuliaDaemon.jl (`jld`).

Used by ``run_julia.sh`` so trials can run on the stock ``swerebenchv2/*`` task
images without building a custom overlay image.
"""

from __future__ import annotations

import os
import shlex
from typing import override

from harbor.agents.installed.mini_swe_agent import MiniSweAgent
from harbor.environments.base import BaseEnvironment

DEFAULT_JLD_REV = "f05c9dfd14411de8427c2a77edf263d64166a552"


class MiniSweJldAgent(MiniSweAgent):
    """MiniSweAgent that installs ``jld`` and runs ``jld setup`` during setup."""

    DEFAULT_SETUP_TIMEOUT_SEC = 1080.0

    @override
    async def install(self, environment: BaseEnvironment) -> None:
        await super().install(environment)
        await self._install_jld(environment)

    async def _install_jld(self, environment: BaseEnvironment) -> None:
        jld_rev = os.environ.get("JLD_REV", DEFAULT_JLD_REV)
        quoted_rev = shlex.quote(jld_rev)
        command = (
            "set -euo pipefail; "
            'depot="${JULIA_DEPOT_PATH:-/workspace/.julia}"; '
            'depot="${depot%%:*}"; '
            'jld_bin="$depot/bin/jld"; '
            "mkdir -p /workspace && cd /workspace && "
            'if [ ! -x "$jld_bin" ]; then '
            f'  JLD_REV={quoted_rev} julia --startup-file=no -e '
            '\'using Pkg; Pkg.Apps.add(url="https://github.com/KristofferC/JuliaDaemon.jl", rev=ENV["JLD_REV"])\'; '
            "fi && "
            'if [ -w /usr/local/bin ]; then '
            '  ln -sf "$jld_bin" /usr/local/bin/jld; '
            "else "
            '  mkdir -p "$HOME/.local/bin" && ln -sf "$jld_bin" "$HOME/.local/bin/jld"; '
            "fi && "
            'export PATH="$(dirname "$jld_bin"):$PATH" && '
            "jld setup && "
            "jld --help >/dev/null"
        )
        await self.exec_as_agent(environment, command=command)
