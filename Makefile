.PHONY: build-images db-up rust-check rust-test rust-fmt flutter-analyze flutter-test flutter-codegen stack-up stack-down

build-images:
	docker compose --profile tools build

db-up:
	docker compose up -d postgres

rust-check: db-up
	docker compose run --rm rust cargo check --all-targets
	docker compose run --rm rust cargo clippy --all-targets -- -D warnings

rust-test: db-up
	docker compose run --rm rust cargo test

rust-fmt:
	docker compose run --rm rust cargo fmt --all

flutter-codegen:
	docker compose run --rm flutter dart run build_runner build --delete-conflicting-outputs

flutter-analyze:
	docker compose run --rm flutter flutter analyze

flutter-test:
	docker compose run --rm flutter flutter test

stack-up:
	docker compose --profile app up -d postgres backend web

stack-down:
	docker compose --profile app down
