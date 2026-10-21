# raydata — common tasks. `make` (or `make help`) lists them.

.DEFAULT_GOAL := help
.PHONY: help build test test-native fmt demo clean

help: ## List the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  %-12s %s\n", $$1, $$2}'

build: ## The native binary, ./raydata
	rm -f raydata
	ray build --native --release -o raydata src/main.ray

test: ## Tests on the VM
	ray test

test-native: ## The same tests as native binaries
	ray test --native

fmt: ## Format the sources
	ray fmt -w src/*.ray tests/*.ray

demo: build ## A few queries over examples/
	cd examples && ../raydata sales.csv --schema
	cd examples && ../raydata sales.csv 'derive total = price * qty * (1 - coalesce(discount, 0) / 100) | group city: sum(total), count(), mean(price) | sort -sum_total'
	cd examples && ../raydata sales.csv 'where qty >= 2 || product == "monitor" | select city, product, qty | left join cities.csv on city | sort country, -qty' -f md

clean: ## Remove the binary
	rm -f raydata
