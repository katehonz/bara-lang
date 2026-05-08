.PHONY: build test clean run-example

NIMCACHE = nimcache

build:
	nim c -o:cljnim src/cljnim.nim

test:
	nim c -r tests/test_reader.nim

run-example: build
	./cljnim run examples/hello.clj

clean:
	rm -f cljnim
	rm -rf $(NIMCACHE)
	find . -name "*_generated.nim" -delete
	find . -name "*_generated" -delete
