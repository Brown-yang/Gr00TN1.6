#!/usr/bin/env bash
set -euxo pipefail

# Get the directory where this script is located
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
PROJECT_REPO="$SCRIPT_DIR/../../../.."
ROBOCASA_GR1_TABLETOP_TASKS_REPO="$PROJECT_REPO/external_dependencies/robocasa-gr1-tabletop-tasks"
UV_ENV="$SCRIPT_DIR/robocasa_uv"

# Optional: if you want to avoid hardlink warnings with uv cache
# export UV_LINK_MODE=copy

# 离线时可跳过：SKIP_SUBMODULE_UPDATE=1
SKIP_SUBMODULE_UPDATE=${SKIP_SUBMODULE_UPDATE:-0}
if [[ "$SKIP_SUBMODULE_UPDATE" == "0" ]]; then
  git submodule update --init $ROBOCASA_GR1_TABLETOP_TASKS_REPO
else
  echo "Skipping git submodule update (SKIP_SUBMODULE_UPDATE=1)"
fi

# Ensure build tools (mirrors your LIBERO flow)
# python -m pip install cmake==3.18.4

# 虚拟环境：FRESH_VENV=1（默认）会删掉 robocasa_uv 重建；FRESH_VENV=0 复用已有 .venv，只补装依赖。
FRESH_VENV=${FRESH_VENV:-1}
if [[ "$FRESH_VENV" == "1" ]]; then
  rm -rf "$UV_ENV"
  mkdir -p "$UV_ENV"
  uv venv "$UV_ENV/.venv" --python 3.10
else
  mkdir -p "$UV_ENV"
  if [[ ! -d "$UV_ENV/.venv" ]]; then
    uv venv "$UV_ENV/.venv" --python 3.10
  fi
fi
source "$UV_ENV/.venv/bin/activate"

# Make sure the venv has a build backend
uv pip install setuptools wheel

# PyTorch: default PyPI. 本地 torch 2.5.1 wheel（与脚本版本一致）：
#   LOCAL_TORCH_WHEELS_DIR=/mydata/wheels bash setup_RoboCasaGR1TabletopTasks.sh
# 默认查找：torch-2.5.1-cp310-cp310-manylinux1_x86_64.whl
# 同目录若有 torchvision-0.20.1-cp310-cp310-manylinux1_x86_64.whl 则一并本地安装；否则只从索引装 torchvision==0.20.1（需网络）。
# 也可显式：TORCH_WHEEL=... TORCHVISION_WHEEL=...
LOCAL_TORCH_WHEELS_DIR=${LOCAL_TORCH_WHEELS_DIR:-}
TORCH_WHEEL=${TORCH_WHEEL:-}
TORCHVISION_WHEEL=${TORCHVISION_WHEEL:-}
if [[ -n "$LOCAL_TORCH_WHEELS_DIR" ]]; then
  TORCH_WHEEL="${TORCH_WHEEL:-$LOCAL_TORCH_WHEELS_DIR/torch-2.5.1-cp310-cp310-manylinux1_x86_64.whl}"
  TORCHVISION_WHEEL="${TORCHVISION_WHEEL:-$LOCAL_TORCH_WHEELS_DIR/torchvision-0.20.1-cp310-cp310-manylinux1_x86_64.whl}"
fi

if [[ -n "$TORCH_WHEEL" && -f "$TORCH_WHEEL" ]]; then
  uv pip install "$TORCH_WHEEL"
  if [[ -n "$TORCHVISION_WHEEL" && -f "$TORCHVISION_WHEEL" ]]; then
    uv pip install "$TORCHVISION_WHEEL"
  else
    echo "No local torchvision-0.20.1 wheel; installing torchvision==0.20.1 from index" >&2
    uv pip install torchvision==0.20.1
  fi
else
  if [[ -n "$LOCAL_TORCH_WHEELS_DIR" ]]; then
    echo "Local torch wheel not found at: $TORCH_WHEEL; using PyPI for torch+torchvision" >&2
  fi
  uv pip install torch==2.5.1 torchvision==0.20.1
fi

# flash-attn: RoboCasa 仿真评测一般不需要；默认跳过，避免访问 GitHub 下载预编译 wheel 失败或源码构建缺依赖。
# 若用 torch 2.5.1，不要用 ...torch2.7... 的 flash_attn wheel（ABI 不匹配）。
# 需要时再打开：INSTALL_FLASH_ATTN=1
# 离线 / 网络不稳：用与当前 torch 版本匹配的本地 wheel：
#   FLASH_ATTN_WHEEL=/mydata/wheels/flash_attn-....whl INSTALL_FLASH_ATTN=1 bash ...
INSTALL_FLASH_ATTN=${INSTALL_FLASH_ATTN:-0}
if [[ "$(uname -s)" == "Linux" && "$INSTALL_FLASH_ATTN" == "1" ]]; then
  FLASH_ATTN_WHEEL=${FLASH_ATTN_WHEEL:-}
  if [[ -n "$FLASH_ATTN_WHEEL" && -f "$FLASH_ATTN_WHEEL" ]]; then
    uv pip install "$FLASH_ATTN_WHEEL"
  else
    # flash-attn 的 setup 在 --no-build-isolation 下会用到 psutil 等，但未声明为 build 依赖
    uv pip install psutil packaging ninja
    uv pip install --no-build-isolation flash-attn==2.7.4.post1 || echo "flash-attn install skipped/failed; continuing"
  fi
else
  echo "Skipping flash-attn (set INSTALL_FLASH_ATTN=1 to enable, or use FLASH_ATTN_WHEEL for offline)"
fi

# Core sim deps: robosuite first (as per README), then this repo editable
# README: https://github.com/robocasa/robocasa-gr1-tabletop-tasks
# 本地上传源码：ROBOSUITE_PATH=/path/to/robosuite-1.5.1（需 v1.5.1）
ROBOSUITE_PATH=${ROBOSUITE_PATH:-}
if [[ -n "$ROBOSUITE_PATH" ]]; then
  [[ -d "$ROBOSUITE_PATH" ]] || { echo "ROBOSUITE_PATH is not a directory: $ROBOSUITE_PATH" >&2; exit 1; }
  uv pip install -e "$ROBOSUITE_PATH"
else
  uv pip install "git+https://github.com/ARISE-Initiative/robosuite.git@v1.5.1"
fi

# The repo’s requirements.txt only contains "-e .", so just install editable.
uv pip install -e "$ROBOCASA_GR1_TABLETOP_TASKS_REPO" --config-settings editable_mode=compat

# Optional: your eval stack uses gymnasium
uv pip install gymnasium==0.29.1 pydantic av==15.0.0 zmq transformers==4.51.3 msgpack==1.1.0 msgpack-numpy==0.4.8

# Make your project importable without re-resolving deps
uv pip install --editable "$PROJECT_REPO" --no-deps

# Optional: lower robosuite simulation timestep to 0.005 for headless stability
# python - <<'PY'
# import importlib, re
# try:
#     rs = importlib.import_module("robosuite.macros_private")
#     path = rs.__file__
# except Exception:
#     rs = importlib.import_module("robosuite.macros")
#     path = rs.__file__
# txt = open(path, "r", encoding="utf-8").read()
# new = re.sub(r"(SIMULATION_TIMESTEP\s*=\s*)([0-9.]+)", r"\g<1>0.005", txt)
# if txt != new:
#     open(path, "w", encoding="utf-8").write(new)
#     print(f"Updated SIMULATION_TIMESTEP in {path}")
# else:
#     print("No SIMULATION_TIMESTEP change needed")
# PY

# Assets (per README)。无公网 / 下载脚本报错（如 Errno 99、超时）时请跳过，并在有网络的机器下好资源后拷到服务器：
#   SKIP_DOWNLOAD_ASSETS=1 bash ...
SKIP_DOWNLOAD_ASSETS=${SKIP_DOWNLOAD_ASSETS:-0}
if [[ "$SKIP_DOWNLOAD_ASSETS" == "0" ]]; then
  echo "asset download enabled (SKIP_DOWNLOAD_ASSETS=0)"
  # Allow using HF mirror (e.g. hf-mirror) when huggingface.co is not reachable.
  # Example:
  #   export HF_ENDPOINT=https://hf-mirror.com
  echo "HF_ENDPOINT=${HF_ENDPOINT:-<unset>}"
  python "$ROBOCASA_GR1_TABLETOP_TASKS_REPO/robocasa/scripts/download_tabletop_assets.py" -y
else
  echo "Skipping tabletop assets download (SKIP_DOWNLOAD_ASSETS=1)"
fi

# 未下载资产时 gym.make 可能失败；离线装环境可跳过：RUN_SANITY_TEST=0
RUN_SANITY_TEST=${RUN_SANITY_TEST:-1}
if [[ "$RUN_SANITY_TEST" == "1" ]]; then
  echo "Running Sanity Test"
  python - <<'PY'
import os
os.environ.setdefault("MUJOCO_GL", "egl")
os.environ.setdefault("PYOPENGL_PLATFORM", "egl")
import gymnasium as gym, robocasa, robosuite
import robocasa.utils.gym_utils.gymnasium_groot
print("Imports OK:", robosuite.__version__)
env = gym.make("gr1_unified/PnPCanToDrawerClose_GR1ArmsAndWaistFourierHands_Env", enable_render=True)
print("Env OK:", type(env))
PY
else
  echo "Skipping sanity test (RUN_SANITY_TEST=0)"
fi