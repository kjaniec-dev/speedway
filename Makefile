.PHONY: run play test check smoke sim heatsim compsim love release web clean

# Pass game options with ARGS, e.g.  make play ARGS="--humans=2 --heats=8 --profile=simulation"
run:            ## play with dev tools (telemetry, tuning, debug keys)
	love . --dev $(ARGS)

play:           ## play as the arcade build would (no dev tools)
	love . $(ARGS)

test:           ## automated tests (LuaJIT and Lua 5.1 when available)
	@for lua in luajit lua5.1; do command -v $$lua >/dev/null && $$lua tests/run.lua || true; done

check:          ## lint + tests + headless simulation
	sh tools/check.sh

smoke:          ## the real app under Xvfb with a scripted player (FULL=1 for every scenario)
	sh tools/smoke.sh $(if $(FULL),full)

sim:            ## headless test-driver laps per racing line and profile (G0 handling)
	luajit tools/simrun.lua 4

heatsim:        ## competitive 4-rider AI heats: win rate by gate and line (HEATS=100 MODE=mixed)
	luajit tools/heatsim.lua $(or $(HEATS),100) all $(or $(MODE),mixed)

compsim:        ## full AI competitions through the real session (N=20 HEATS=4)
	luajit tools/compsim.lua $(or $(N),20) $(or $(HEATS),4) all

love:           ## package build/speedway.love (no tests/tools/docs)
	mkdir -p build
	rm -f build/speedway.love
	zip -9 -q -r build/speedway.love main.lua conf.lua src config tracks stadiums assets -x 'config/tuning_*'

release:        ## production package build/speedway-release.love: allow_dev = false (no dev tools, no direct launch)
	sh tools/release.sh

web: love       ## browser build via love.js (see docs/browser.md)
	sh tools/web/build.sh

clean:
	rm -rf build
