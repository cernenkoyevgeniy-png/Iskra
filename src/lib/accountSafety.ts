import { supabase } from '@/lib/supabase';

export type AccountRestriction = {
  active: boolean;
  enforcement_id: string;
  enforcement_type: 'suspension' | 'ban';
  public_message: string;
  ends_at: string | null;
  created_at: string;
  appeal: {
    id: string;
    status: 'submitted' | 'reviewing' | 'accepted' | 'rejected';
    statement: string;
    decision_note: string | null;
    created_at: string;
    reviewed_at: string | null;
  } | null;
};

export async function getMyAccountEnforcementStatus(): Promise<AccountRestriction | null> {
  const { data, error } = await supabase.rpc('get_my_account_enforcement_status');
  if (error) throw error;
  if (!data || data.active !== true) return null;
  return data as AccountRestriction;
}

export async function createAccountEnforcementAppeal(
  enforcementId: string,
  statement: string,
): Promise<void> {
  const { error } = await supabase.rpc('create_account_enforcement_appeal', {
    p_enforcement_id: enforcementId,
    p_statement: statement,
  });
  if (error) throw error;
}
