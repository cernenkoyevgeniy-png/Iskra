export const COMMUNITY_RULES_VERSION: string;
export const PERSONAL_DATA_CONSENT_VERSION: string;
export const PRIVACY_POLICY_VERSION: string;

export type SignupConsents = {
  communityRules: boolean;
  personalData: boolean;
  privacyPolicy: boolean;
};

export function buildSignupConsentMetadata(consents: SignupConsents): {
  accepted_community_rules_version: string;
  accepted_personal_data_consent_version: string;
  accepted_privacy_policy_version: string;
};
