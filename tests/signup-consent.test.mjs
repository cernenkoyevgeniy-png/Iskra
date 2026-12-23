import test from 'node:test';
import assert from 'node:assert/strict';
import {
  COMMUNITY_RULES_VERSION,
  PERSONAL_DATA_CONSENT_VERSION,
  PRIVACY_POLICY_VERSION,
  buildSignupConsentMetadata,
} from '../src/lib/signupConsent.js';

test('signup metadata contains all three independently versioned confirmations', () => {
  assert.deepEqual(
    buildSignupConsentMetadata({ communityRules: true, personalData: true, privacyPolicy: true }),
    {
      accepted_community_rules_version: COMMUNITY_RULES_VERSION,
      accepted_personal_data_consent_version: PERSONAL_DATA_CONSENT_VERSION,
      accepted_privacy_policy_version: PRIVACY_POLICY_VERSION,
    },
  );
});

test('signup metadata rejects missing community rules confirmation', () => {
  assert.throws(
    () => buildSignupConsentMetadata({ communityRules: false, personalData: true, privacyPolicy: true }),
    /Необходимо отдельно подтвердить/,
  );
});

test('signup metadata rejects missing personal data consent', () => {
  assert.throws(
    () => buildSignupConsentMetadata({ communityRules: true, personalData: false, privacyPolicy: true }),
    /Необходимо отдельно подтвердить/,
  );
});

test('signup metadata rejects missing privacy policy acknowledgement', () => {
  assert.throws(
    () => buildSignupConsentMetadata({ communityRules: true, personalData: true, privacyPolicy: false }),
    /Необходимо отдельно подтвердить/,
  );
});

test('truthy non-boolean values cannot substitute for explicit checkboxes', () => {
  assert.throws(
    () => buildSignupConsentMetadata({ communityRules: 'yes', personalData: true, privacyPolicy: true }),
    /Необходимо отдельно подтвердить/,
  );
});
