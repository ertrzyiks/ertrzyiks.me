terraform {
  required_providers {
    dokku = {
      source  = "aliksend/dokku"
      version = "1.0.24"
    }

    onepassword = {
      source  = "1Password/onepassword"
      version = "3.3.1"
    }

    checkly = {
      source  = "checkly/checkly"
      version = "1.32.0"
    }
  }

  backend "remote"  {
    organization = "ertrzyiks"
    workspaces {
      name = "prod"
    }
  }
}

provider "onepassword" {}

provider "dokku" {
  ssh_host = var.dokku_ssh_host
  ssh_user = var.dokku_ssh_user
  ssh_port = var.dokku_ssh_port
  ssh_cert = var.dokku_ssh_cert
}

provider "checkly" {
  api_key    = var.checkly_api_key
  account_id = var.checkly_account_id
}

# NOTE: Terraform only manages resources defined in this configuration.
# Existing Dokku apps not defined here will NOT be affected or destroyed.
# Terraform will only create, update, or destroy the apps explicitly declared below.

# Blog app
resource "dokku_app" "blog" {
  app_name = "blog"

  domains = ["blog.ertrzyiks.me"]
}

# Home app
resource "dokku_app" "home" {
  app_name = "home"

  domains = ["ertrzyiks.me"]
}

# Woodtime API app
resource "dokku_app" "woodtime_api" {
  app_name = "woodtime-api"

  config = {
    CONFIG_SESSION_SECRET =  data.onepassword_item.woodtime_api_config_session_secret.password
  }

  domains  = ["woodtime-api.ertrzyiks.me"]

  storage = {
    woodtime-api = {
      mount_path = "/app/apps/api/data"
    }
  }
}

resource "dokku_app" "yummy_release" {
  app_name = "yummy-release"

  config = {
    APP_ENVIRONMENT = "production"
    NODE_MODULES_CACHE = true
    GITHUB_TOKEN = data.onepassword_item.yummy_release_github_token.password
    HYGRAPH_SECRET = data.onepassword_item.yummy_release_hygraph_secret.password
    SENTRY_DSN = data.onepassword_item.yummy_release_sentry_dsn.password
    STATSIG_SECRET_KEY = data.onepassword_item.yummy_release_statsig_secret_key.password
  }

  domains = ["yummy-release.ertrzyiks.me"]
}

resource "dokku_app" "yummy_next" {
  app_name = "yummy-next"

  config = {
    NEXT_PUBLIC_STATSIG_CLIENT_KEY = "client-EfXZkJjxGG8j8o2QhZP3aJosLszWNeMR1ouYy9aberF"
    STATSIG_SERVER_KEY = data.onepassword_item.yummy_next_statsig_server_key.password
    ALGOLIA_SEARCH_KEY = data.onepassword_item.yummy_next_algolia_search_key.password
  }

  domains = ["kuchnia-yummy.pl"]
}

# Task Manager app (Jobs API server, see #248). Also runs extract-action-items, sync-todoist, and
# the library-loan -> Google Calendar sync workers, all as extra bullmq.Worker instances started
# directly inside server.ts (see that file) rather than as separate Dokku process types — a single
# `web` process covers everything, no `dokku ps:scale` step needed. extract-action-items used to be
# a Mac-only LaunchAgent instead (#251, removed) — see apps/task-manager/README.md's "Email
# action-item extraction" section for what changed.
resource "dokku_app" "task_manager" {
  app_name = "task-manager"

  config = {
    REDIS_URL             = data.onepassword_item.personal_assistant_task_manager_redis_url.password
    JOBS_API_BEARER_TOKEN = data.onepassword_item.personal_assistant_jobs_api_bearer_token.password
    # Optional: Bull Board's Basic Auth guard only activates once both are set (#296/#311) —
    # provisioned here so it's always active in production.
    TASK_MANAGER_BULL_BOARD_BASIC_AUTH_USERNAME = data.onepassword_item.personal_assistant_task_manager_bull_board.username
    TASK_MANAGER_BULL_BOARD_BASIC_AUTH_PASSWORD = data.onepassword_item.personal_assistant_task_manager_bull_board.password
    # Optional: the sync-todoist worker only starts once this is set (server.ts) — a personal API
    # token, no OAuth client/refresh-token pair needed (unlike GOOGLE_CALENDAR_* below).
    TODOIST_API_TOKEN = data.onepassword_item.task_manager_todoist_api_token.password
    # Not a secret (see GOOGLE_CALENDAR_ID below for the same reasoning) — the "personal" Todoist
    # project new tasks are created in, rather than the Inbox.
    TODOIST_PROJECT_ID = "6hQpWr89qF4wgf7W"

    # Optional: the library sync workers only start once all five (six with the id below) are
    # set (server.ts) — see scripts/calendar-oauth for how to provision the Calendar refresh
    # token; client id/secret again come from the shared personal_assistant_google_oauth_client
    # item (#343).
    WBPG_USERNAME = data.onepassword_item.task_manager_wbpg_login.username
    WBPG_PASSWORD = data.onepassword_item.task_manager_wbpg_login.password
    # Optional second library card, pooled onto the same calendar as the one above. Both or
    # neither: a username without its password fails the app's startup on purpose (see
    # libraryConfig.ts).
    WBPG_SECONDARY_USERNAME       = data.onepassword_item.task_manager_wbpg_secondary_login.username
    WBPG_SECONDARY_PASSWORD       = data.onepassword_item.task_manager_wbpg_secondary_login.password
    GOOGLE_CALENDAR_CLIENT_ID     = data.onepassword_item.personal_assistant_google_oauth_client.username
    GOOGLE_CALENDAR_CLIENT_SECRET = data.onepassword_item.personal_assistant_google_oauth_client.password
    GOOGLE_CALENDAR_REFRESH_TOKEN = data.onepassword_item.task_manager_google_calendar_refresh_token.password
    # Not a secret (a Calendar ID doesn't grant access on its own — the refresh token above is
    # what does), so it's a plain literal here rather than a 1Password item. The "Dom" calendar,
    # not the refresh token account's primary one — see googleCalendar.ts's GOOGLE_CALENDAR_ID.
    GOOGLE_CALENDAR_ID = "beff7d227de04ef6e92cec0deea77b7ef9e1a89346af7d76b047d90fff377d1c@group.calendar.google.com"

    # Optional: the extract-action-items worker only starts once all four of these are set
    # (server.ts) — see apps/task-manager/README.md's "Email action-item extraction" section. The
    # same shared gmail.readonly credential personal_assistant uses below, not a separate one
    # (#236) — client id/secret from personal_assistant_google_oauth_client (#343), same as
    # GOOGLE_CALENDAR_CLIENT_* above.
    GMAIL_CLIENT_ID     = data.onepassword_item.personal_assistant_google_oauth_client.username
    GMAIL_CLIENT_SECRET = data.onepassword_item.personal_assistant_google_oauth_client.password
    GMAIL_REFRESH_TOKEN = data.onepassword_item.personal_assistant_gcloud_oauth_refresh_token.password
    OPENROUTER_API_KEY  = data.onepassword_item.task_manager_openrouter_api_key.password

    # Optional: trend-event emission to Axiom (#315) — a no-op in both jobProcessor.ts and
    # todoistJobProcessor.ts until both are set. Separate dataset/token from
    # personal_assistant's own below, per #315's resolution (one dataset per service).
    AXIOM_TOKEN   = data.onepassword_item.task_manager_axiom.password
    AXIOM_DATASET = data.onepassword_item.task_manager_axiom.username

    # Optional: error monitoring via Sentry (see src/sentry.ts) — a no-op in server.ts until
    # set. Its own Sentry project, separate from personal_assistant's below, same by-service
    # split as the Axiom dataset above.
    SENTRY_DSN = data.onepassword_item.task_manager_sentry_dsn.password
  }

  domains = ["task-manager.ertrzyiks.me"]

  # `DATABASE_PATH` defaults to /app/data/library.sqlite (see libraryConfig.ts) — this is where
  # the library-loan sync worker's loans snapshot lives across redeploys.
  storage = {
    task-manager = {
      mount_path = "/app/data"
    }
  }
}

# Personal Assistant app (email orchestration service, see #250)
resource "dokku_app" "personal_assistant" {
  app_name = "personal-assistant"

  config = {
    # Client id/secret come from the shared personal_assistant_google_oauth_client item (#343),
    # same as task-manager's GOOGLE_CALENDAR_CLIENT_* above.
    GMAIL_CLIENT_ID       = data.onepassword_item.personal_assistant_google_oauth_client.username
    GMAIL_CLIENT_SECRET   = data.onepassword_item.personal_assistant_google_oauth_client.password
    GMAIL_REFRESH_TOKEN   = data.onepassword_item.personal_assistant_gcloud_oauth_refresh_token.password
    JOBS_API_BEARER_TOKEN = data.onepassword_item.personal_assistant_jobs_api_bearer_token.password
    JOBS_API_BASE_URL     = "https://task-manager.ertrzyiks.me"
    # Required: the snapshot dashboard (#297/#312) won't start without both set.
    PERSONAL_ASSISTANT_DASHBOARD_BASIC_AUTH_USERNAME = data.onepassword_item.personal_assistant_dashboard_basic_auth.username
    PERSONAL_ASSISTANT_DASHBOARD_BASIC_AUTH_PASSWORD = data.onepassword_item.personal_assistant_dashboard_basic_auth.password

    # Optional: trend-event emission to Axiom (#315) — a no-op in poller.ts until both are set.
    # Separate dataset/token from task_manager's own above, per #315's resolution (one dataset
    # per service).
    AXIOM_TOKEN   = data.onepassword_item.personal_assistant_axiom.password
    AXIOM_DATASET = data.onepassword_item.personal_assistant_axiom.username

    # Optional: error monitoring via Sentry (see src/sentry.ts) — a no-op in server.ts until
    # set. Its own Sentry project, separate from task_manager's above, same by-service split as
    # the Axiom dataset above.
    SENTRY_DSN = data.onepassword_item.personal_assistant_sentry_dsn.password
  }

  domains = ["personal-assistant.ertrzyiks.me"]

  storage = {
    personal-assistant = {
      mount_path = "/app/data"
    }
  }
}

# Kuga app (code lives in a separate repo, not under apps/)
resource "dokku_app" "kuga" {
  app_name = "kuga"

  domains = ["kuga.ertrzyiks.me"]
}

# Chronicles app: read-only public site of a personal history research catalog. Code lives in a
# separate private repo, deployed with `git push dokku main` (Dockerfile build, static nginx).
resource "dokku_app" "chronicles" {
  app_name = "chronicles"

  domains = ["chronicles.ertrzyiks.me"]
}

# Created by hand for its first deploy, before this config existed; adopt it instead of recreating.
import {
  to = dokku_app.chronicles
  id = "chronicles"
}

# kstatus app (manually managed status page)
resource "dokku_app" "kstatus" {
  app_name = "kstatus"

  config = {
    # Required: the admin Basic Auth guard only activates once both are set — see
    # apps/kstatus/src/config.ts. Left unset (as in local dev) it's wide open, so this must always
    # be provisioned in production.
    KSTATUS_ADMIN_BASIC_AUTH_USERNAME = data.onepassword_item.kstatus_admin_basic_auth.username
    KSTATUS_ADMIN_BASIC_AUTH_PASSWORD = data.onepassword_item.kstatus_admin_basic_auth.password
  }

  domains = ["kstatus.ertrzyiks.me"]

  storage = {
    kstatus = {
      mount_path = "/app/data"
    }
  }
}

