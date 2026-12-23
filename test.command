#!/bin/bash
# يختبر على محاكي الآيفون (اللقطات في build/shots)، وإذا نجح يبني النسخة ويحفظها في سطح المكتب
cd "$(dirname "$0")" || exit 1
bash build.command test; CODE=$?
cp build/last-build.log build/last-test.log
[ $CODE -eq 0 ] && bash build.command
