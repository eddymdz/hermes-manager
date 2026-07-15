.PHONY: validate sync up down restart logs shell init deploy deploy-prod bootstrap

validate:
	./scripts/validate.sh

sync:
	./scripts/sync-profiles.sh

up: sync
	docker compose up -d

down:
	docker compose down

restart: sync
	docker compose restart hermes

logs:
	docker compose logs -f hermes

shell:
	docker compose exec hermes bash

init:
	./scripts/init-local.sh

deploy:
	./scripts/deploy.sh --pull

deploy-prod:
	./scripts/deploy.sh --production --pull

bootstrap:
	sudo ./scripts/bootstrap-server.sh
