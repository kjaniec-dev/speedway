.PHONY: run play test check sim love web clean

run:            ## play with dev tools (telemetry, tuning, debug keys)
	love . --dev

play:           ## play as the arcade build would (no dev tools)
	love .

test:           ## automated tests (LuaJIT and Lua 5.1 when available)
	@for lua in luajit lua5.1; do command -v $$lua >/dev/null && $$lua tests/run.lua || true; done

check:          ## lint + tests + headless simulation
	sh tools/check.sh

sim:            ## headless bot laps per racing line and profile
	luajit tools/simrun.lua 4

love:           ## package build/speedway.love (no tests/tools/docs)
	mkdir -p build
	rm -f build/speedway.love
	zip -9 -q -r build/speedway.love main.lua conf.lua src config tracks -x 'config/tuning_*'

web: love       ## browser build via love.js (see docs/browser.md)
	sh tools/web/build.sh

clean:
	rm -rf build
