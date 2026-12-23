export const ISKRA_TEST_ALLOWED_HOST: string;

export type IntegrationEnvironment = Record<string, string | undefined>;

export type IntegrationConfig =
  | { enabled: false; valid: false; error: string }
  | { enabled: true; valid: false; error: string }
  | {
      enabled: true;
      valid: true;
      credentials: {
        url: string;
        anonKey: string;
        emailA: string;
        passwordA: string;
        emailB: string;
        passwordB: string;
      };
    };

export function getIntegrationConfig(env?: IntegrationEnvironment): IntegrationConfig;
