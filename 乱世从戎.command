#!/bin/zsh
# 双击启动（macOS）。需要已安装 Godot 4.7+。
cd "$(dirname "$0")" || exit 1
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
# 头一次运行（或刚更新过素材）要先让 Godot 导入人物与战马的模型
if ! ls .godot/imported/mannequin.gltf-*.scn >/dev/null 2>&1 || ! ls .godot/imported/horse.fbx-*.scn >/dev/null 2>&1 || ! ls .godot/imported/head.gltf-*.scn >/dev/null 2>&1; then
	echo "首次运行：正在导入模型素材……"
	godot --headless --path . --import >/dev/null 2>&1
fi
exec godot --path .
