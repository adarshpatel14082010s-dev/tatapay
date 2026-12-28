// App database shape, kept in the project so screens stay type-checked until the Cloud database holds these tables.
export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.18"
  }
  public: {
    Tables: {
      admin_audit_log: {
        Row: {
          action: string
          actor_id: string
          created_at: string
          details: NonNullable<Json>
          id: number
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id: string
          created_at?: string
          details?: NonNullable<Json>
          id?: never
        }
        Update: {
          action?: string
          actor_id?: string
          created_at?: string
          details?: NonNullable<Json>
          id?: never
        }
        Relationships: []
      }
      deposit_orders: {
        Row: {
          amount: number
          created_at: string
          id: string
          status: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          id?: string
          status?: string | null
          user_id?: string | null
        }
        Update: {
          amount?: number
          created_at?: string
          id?: string
          status?: string | null
          user_id?: string | null
        }
        Relationships: []
      }
      deposits: {
        Row: {
          amount: number
          bonus: number | null
          bonus_rate_snapshot: number | null
          cancelled_at: string | null
          created_at: string
          expires_at: string | null
          extra_bonus: number
          id: string
          network: string | null
          order_no: string | null
          payer_account: string | null
          payer_wallet: string | null
          payment_method: string
          proof_path: string
          receiver_account_id: string | null
          receiver_address: string | null
          reviewed_at: string | null
          status: string
          txid: string | null
          user_id: string
          utr: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          bonus?: number | null
          bonus_rate_snapshot?: number | null
          cancelled_at?: string | null
          created_at?: string
          expires_at?: string | null
          extra_bonus?: number
          id?: string
          network?: string | null
          order_no?: string | null
          payer_account?: string | null
          payer_wallet?: string | null
          payment_method?: string
          proof_path: string
          receiver_account_id?: string | null
          receiver_address?: string | null
          reviewed_at?: string | null
          status?: string
          txid?: string | null
          user_id?: string
          utr: string
        }
        Update: {
          amount?: number
          bonus?: number | null
          bonus_rate_snapshot?: number | null
          cancelled_at?: string | null
          created_at?: string
          expires_at?: string | null
          extra_bonus?: number
          id?: string
          network?: string | null
          order_no?: string | null
          payer_account?: string | null
          payer_wallet?: string | null
          payment_method?: string
          proof_path?: string
          receiver_account_id?: string | null
          receiver_address?: string | null
          reviewed_at?: string | null
          status?: string
          txid?: string | null
          user_id?: string
          utr?: string
        }
        Relationships: [
          {
            foreignKeyName: "deposits_receiver_account_id_fkey"
            columns: ["receiver_account_id"]
            isOneToOne: false
            referencedRelation: "payin_accounts"
            referencedColumns: ["id"]
          },
        ]
      }
      daily_deposit_bonus_claims: {
        Row: {
          approved_deposit_total: number
          bonus_amount: number
          created_at: string
          deposit_day: string
          id: string
          threshold_amount: number
          user_id: string
          wallet_credit_id: string
        }
        Insert: {
          approved_deposit_total: number
          bonus_amount: number
          created_at?: string
          deposit_day: string
          id?: string
          threshold_amount: number
          user_id: string
          wallet_credit_id: string
        }
        Update: {
          approved_deposit_total?: number
          bonus_amount?: number
          created_at?: string
          deposit_day?: string
          id?: string
          threshold_amount?: number
          user_id?: string
          wallet_credit_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "daily_deposit_bonus_claims_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "daily_deposit_bonus_claims_wallet_credit_id_fkey"
            columns: ["wallet_credit_id"]
            isOneToOne: true
            referencedRelation: "wallet_credits"
            referencedColumns: ["id"]
          },
        ]
      }
      daily_deposit_bonus_tiers: {
        Row: {
          bonus_amount: number
          threshold_amount: number
        }
        Insert: {
          bonus_amount: number
          threshold_amount: number
        }
        Update: {
          bonus_amount?: number
          threshold_amount?: number
        }
        Relationships: []
      }
      newbie_deposit_bonus_claims: {
        Row: {
          approved_deposit_total: number
          bonus_amount: number
          created_at: string
          id: string
          user_id: string
          wallet_credit_id: string
        }
        Insert: {
          approved_deposit_total: number
          bonus_amount: number
          created_at?: string
          id?: string
          user_id: string
          wallet_credit_id: string
        }
        Update: {
          approved_deposit_total?: number
          bonus_amount?: number
          created_at?: string
          id?: string
          user_id?: string
          wallet_credit_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "newbie_deposit_bonus_claims_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "newbie_deposit_bonus_claims_wallet_credit_id_fkey"
            columns: ["wallet_credit_id"]
            isOneToOne: true
            referencedRelation: "wallet_credits"
            referencedColumns: ["id"]
          },
        ]
      }
      p2p_transactions: {
        Row: {
          created_at: string
          expected_amount: number
          extracted_utr: string
          id: string
          receiver_id: string
          screenshot_url: string
          sender_id: string
          status: string
          verified_at: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          expected_amount: number
          extracted_utr: string
          id?: string
          receiver_id: string
          screenshot_url: string
          sender_id: string
          status?: string
          verified_at?: string | null
        }
        Update: {
          created_at?: string
          expected_amount?: number
          extracted_utr?: string
          id?: string
          receiver_id?: string
          screenshot_url?: string
          sender_id?: string
          status?: string
          verified_at?: string | null
        }
        Relationships: []
      }
      payin_accounts: {
        Row: {
          created_at: string
          id: string
          is_active: boolean
          payee_name: string
          upi_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          is_active?: boolean
          payee_name: string
          upi_id: string
        }
        Update: {
          created_at?: string
          id?: string
          is_active?: boolean
          payee_name?: string
          upi_id?: string
        }
        Relationships: []
      }
      platform_settings: {
        Row: {
          announcement_active: boolean
          announcement_body: string
          announcement_image_path: string | null
          announcement_title: string
          faqs: NonNullable<Json>
          first_deposit_bonus: number
          first_deposit_bonus_tiers: NonNullable<Json>
          first_deposit_minimum: number
          id: boolean
          inr_bonus_rate: number
          inr_deposits_enabled: boolean
          inr_max_deposit: number
          inr_min_deposit: number
          min_withdrawal: number
          referral_enabled: boolean
          referral_ends_at: string | null
          referral_reward: number
          referral_starts_at: string | null
          support_contact: string
          second_deposit_bonus_tiers: NonNullable<Json>
          updated_at: string
          updated_by: string | null
          usdt_bsc20_address: string
          usdt_deposits_enabled: boolean
          usdt_trc20_address: string
          withdrawal_methods: string[]
          withdrawals_enabled: boolean
        }
        ComputedFields: never
        Insert: {
          announcement_active?: boolean
          announcement_body?: string
          announcement_image_path?: string | null
          announcement_title?: string
          faqs?: NonNullable<Json>
          first_deposit_bonus?: number
          first_deposit_bonus_tiers?: NonNullable<Json>
          first_deposit_minimum?: number
          id?: boolean
          inr_bonus_rate?: number
          inr_deposits_enabled?: boolean
          inr_max_deposit?: number
          inr_min_deposit?: number
          min_withdrawal?: number
          referral_enabled?: boolean
          referral_ends_at?: string | null
          referral_reward?: number
          referral_starts_at?: string | null
          support_contact?: string
          second_deposit_bonus_tiers?: NonNullable<Json>
          updated_at?: string
          updated_by?: string | null
          usdt_bsc20_address?: string
          usdt_deposits_enabled?: boolean
          usdt_trc20_address?: string
          withdrawal_methods?: string[]
          withdrawals_enabled?: boolean
        }
        Update: {
          announcement_active?: boolean
          announcement_body?: string
          announcement_image_path?: string | null
          announcement_title?: string
          faqs?: NonNullable<Json>
          first_deposit_bonus?: number
          first_deposit_bonus_tiers?: NonNullable<Json>
          first_deposit_minimum?: number
          id?: boolean
          inr_bonus_rate?: number
          inr_deposits_enabled?: boolean
          inr_max_deposit?: number
          inr_min_deposit?: number
          min_withdrawal?: number
          referral_enabled?: boolean
          referral_ends_at?: string | null
          referral_reward?: number
          referral_starts_at?: string | null
          support_contact?: string
          second_deposit_bonus_tiers?: NonNullable<Json>
          updated_at?: string
          updated_by?: string | null
          usdt_bsc20_address?: string
          usdt_deposits_enabled?: boolean
          usdt_trc20_address?: string
          withdrawal_methods?: string[]
          withdrawals_enabled?: boolean
        }
        Relationships: []
      }
      profiles: {
        Row: {
          created_at: string
          id: string
          invite_code: string | null
          name: string | null
          phone: string | null
          signup_bonus: number
          unique_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id: string
          invite_code?: string | null
          name?: string | null
          phone?: string | null
          signup_bonus?: number
          unique_id: string
        }
        Update: {
          created_at?: string
          id?: string
          invite_code?: string | null
          name?: string | null
          phone?: string | null
          signup_bonus?: number
          unique_id?: string
        }
        Relationships: []
      }
      support_reports: {
        Row: {
          created_at: string
          description: string
          id: string
          issue_type: string
          status: string
          transaction_reference: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description: string
          id?: string
          issue_type: string
          status?: string
          transaction_reference?: string | null
          user_id?: string
        }
        Update: {
          created_at?: string
          description?: string
          id?: string
          issue_type?: string
          status?: string
          transaction_reference?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "support_reports_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      referrals: {
        Row: {
          created_at: string
          earned_at: string | null
          referee_id: string
          referrer_id: string
          reward_amount: number
          status: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          earned_at?: string | null
          referee_id: string
          referrer_id: string
          reward_amount: number
          status?: string
        }
        Update: {
          created_at?: string
          earned_at?: string | null
          referee_id?: string
          referrer_id?: string
          reward_amount?: number
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "referrals_referee_id_fkey"
            columns: ["referee_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "referrals_referrer_id_fkey"
            columns: ["referrer_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      usdt_deposit_settings: {
        Row: {
          bonus_rate: number
          id: boolean
          inr_per_usdt: number
          max_usdt_deposit: number
          min_usdt_deposit: number
        }
        ComputedFields: never
        Insert: {
          bonus_rate: number
          id?: boolean
          inr_per_usdt: number
          max_usdt_deposit: number
          min_usdt_deposit: number
        }
        Update: {
          bonus_rate?: number
          id?: boolean
          inr_per_usdt?: number
          max_usdt_deposit?: number
          min_usdt_deposit?: number
        }
        Relationships: []
      }
      user_aa_consents: {
        Row: {
          aa_handle: string
          consent_id: string
          created_at: string
          expires_at: string
          id: string
          status: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          aa_handle: string
          consent_id: string
          created_at?: string
          expires_at: string
          id?: string
          status?: string
          user_id: string
        }
        Update: {
          aa_handle?: string
          consent_id?: string
          created_at?: string
          expires_at?: string
          id?: string
          status?: string
          user_id?: string
        }
        Relationships: []
      }
      user_roles: {
        Row: {
          id: string
          role: Database["public"]["Enums"]["app_role"]
          user_id: string
        }
        ComputedFields: never
        Insert: {
          id?: string
          role: Database["public"]["Enums"]["app_role"]
          user_id: string
        }
        Update: {
          id?: string
          role?: Database["public"]["Enums"]["app_role"]
          user_id?: string
        }
        Relationships: []
      }
      wallet_credits: {
        Row: {
          amount: number
          created_at: string
          created_by: string
          id: string
          reason: string
          request_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          created_by: string
          id?: string
          reason: string
          request_id: string
          user_id: string
        }
        Update: {
          amount?: number
          created_at?: string
          created_by?: string
          id?: string
          reason?: string
          request_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "wallet_credits_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      withdrawals: {
        Row: {
          account: string
          amount: number
          created_at: string
          id: string
          method: string
          reviewed_at: string | null
          status: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          account: string
          amount: number
          created_at?: string
          id?: string
          method: string
          reviewed_at?: string | null
          status?: string
          user_id: string
        }
        Update: {
          account?: string
          amount?: number
          created_at?: string
          id?: string
          method?: string
          reviewed_at?: string | null
          status?: string
          user_id?: string
        }
        Relationships: []
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      admin_add_wallet_credit: {
        Args: {
          _amount: number
          _reason: string
          _request_id: string
          _user_id: string
        }
        Returns: string
      }
      admin_find_user_for_wallet_credit: {
        Args: { _unique_id: string }
        Returns: {
          phone: string
          unique_id: string
          user_id: string
        }[]
      }
      admin_add_local_admin: {
        Args: { _user_id: string }
        Returns: string
      }
      admin_find_local_admin_candidates: {
        Args: { _search: string }
        Returns: {
          phone: string | null
          unique_id: string
          user_id: string
        }[]
      }
      admin_list_local_admins: {
        Args: Record<PropertyKey, never>
        Returns: {
          granted_at: string
          phone: string | null
          unique_id: string
          user_id: string
        }[]
      }
      admin_revoke_local_admin: {
        Args: { _user_id: string }
        Returns: undefined
      }
      admin_get_daily_approved_deposits: {
        Args: { _days: number }
        Returns: {
          deposit_day: string
          total_amount: number
        }[]
      }
      admin_get_dashboard_summary: {
        Args: Record<PropertyKey, never>
        Returns: {
          pending_deposits_amount: number
          pending_deposits_count: number
          pending_withdrawals_amount: number
          pending_withdrawals_count: number
          registered_users: number
          today_approved_deposit_total: number
          wallet_liability: number
        }[]
      }
      admin_get_today_approved_deposit_total: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      admin_list_users: {
        Args: { _limit: number; _offset: number; _search: string }
        Returns: {
          available_balance: number
          created_at: string
          phone: string
          unique_id: string
          user_id: string
        }[]
      }
      local_admin_has_access: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      local_admin_list_transactions: {
        Args: { _limit: number; _offset: number }
        Returns: {
          amount: number
          counterparty_id: string | null
          created_at: string
          customer_id: string
          payment_method: string | null
          proof_path: string | null
          reference: string | null
          status: string
          transaction_id: string
          transaction_type: string
        }[]
      }
      cancel_deposit_order: { Args: { _order_no: string }; Returns: undefined }
      create_deposit_order: {
        Args: { _amount: number; _payer_account: string; _payer_wallet: string }
        Returns: {
          order_amount: number
          order_created_at: string
          order_expires_at: string
          order_no: string
          order_payee_name: string
          order_payer_account: string
          order_payer_wallet: string
          order_receiver_id: string
          order_upi_id: string
        }[]
      }
      create_usdt_order: {
        Args: { _amount: number; _network: string }
        Returns: {
          bonus_inr: string
          bonus_rate: string
          inr_value: string
          order_address: string
          order_amount: string
          order_created_at: string
          order_expires_at: string
          order_network: string
          order_no: string
        }[]
      }
      expire_deposit_order: { Args: { _order_no: string }; Returns: undefined }
      expire_stale_deposit_orders: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      generate_unique_id: { Args: Record<PropertyKey, never>; Returns: string }
      get_active_deposit_order: {
        Args: Record<PropertyKey, never>
        Returns: {
          order_amount: number
          order_created_at: string
          order_expires_at: string
          order_no: string
          order_payee_name: string
          order_payer_account: string
          order_payer_wallet: string
          order_receiver_id: string
          order_upi_id: string
        }[]
      }
      get_admin_app_settings: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_admin_audit_log: {
        Args: Record<PropertyKey, never>
        Returns: {
          action: string
          actor_id: string
          created_at: string
          details: Json
          id: number
        }[]
      }
      get_my_referrals: {
        Args: Record<PropertyKey, never>
        Returns: {
          referee_name: string
          referee_unique_id: string
          referred_at: string
          reward_amount: number
          reward_status: string
          rewarded_at: string
        }[]
      }
      get_public_app_settings: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      claim_daily_deposit_bonus: {
        Args: { _deposit_day: string }
        Returns: string
      }
      claim_newbie_deposit_bonus: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      get_usdt_deposit_settings: {
        Args: Record<PropertyKey, never>
        Returns: {
          bonus_rate: string
          inr_per_usdt: string
          max_usdt_deposit: string
          min_usdt_deposit: string
        }[]
      }
      has_role: {
        Args: {
          _role: Database["public"]["Enums"]["app_role"]
          _user_id: string
        }
        Returns: boolean
      }
      request_withdrawal: {
        Args: { _account: string; _method: string }
        Returns: string
      }
      review_deposit: {
        Args: { _approve: boolean; _id: string }
        Returns: undefined
      }
      review_withdrawal: {
        Args: { _amount: number; _approve: boolean; _id: string }
        Returns: undefined
      }
      submit_deposit_proof: {
        Args: { _order_no: string; _proof_path: string; _txid: string }
        Returns: undefined
      }
      submit_inr_deposit_proof: {
        Args: { _order_no: string; _proof_path: string }
        Returns: undefined
      }
      update_admin_app_settings: {
        Args: { _settings: Json }
        Returns: undefined
      }
      update_admin_announcement_image: {
        Args: { _image_path: string | null }
        Returns: undefined
      }
    }
    Enums: {
      app_role: "admin" | "user"
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {
      app_role: ["admin", "user"],
    },
  },
} as const
