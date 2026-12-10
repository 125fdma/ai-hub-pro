BEGIN;
ALTER TABLE public.aihub_provider_metrics DROP CONSTRAINT IF EXISTS aihub_provider_metrics_mode_check;
ALTER TABLE public.aihub_provider_metrics ADD CONSTRAINT aihub_provider_metrics_mode_check CHECK(mode IN ('chat','compare','troubleshooting','skill_factory','prompt_factory','fusion','agent'));
COMMIT;
