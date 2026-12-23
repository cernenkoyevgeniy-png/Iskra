export const COMMUNITY_RULES_VERSION = '1.0';
export const PERSONAL_DATA_CONSENT_VERSION = '1.0';
export const PRIVACY_POLICY_VERSION = '0.1';

/**
 * Build the exact signup metadata required by the database auth.users trigger.
 * Consent categories are intentionally separate; one checkbox cannot stand in for another.
 */
export function buildSignupConsentMetadata(consents) {
  if (
    consents?.communityRules !== true ||
    consents?.personalData !== true ||
    consents?.privacyPolicy !== true
  ) {
    throw new Error('Необходимо отдельно подтвердить правила, согласие на обработку данных и ознакомление с политикой конфиденциальности.');
  }

  return {
    accepted_community_rules_version: COMMUNITY_RULES_VERSION,
    accepted_personal_data_consent_version: PERSONAL_DATA_CONSENT_VERSION,
    accepted_privacy_policy_version: PRIVACY_POLICY_VERSION,
  };
}
