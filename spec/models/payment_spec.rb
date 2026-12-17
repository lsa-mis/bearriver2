require 'rails_helper'

RSpec.describe Payment, type: :model do
  describe 'validations' do
    it 'is valid with valid attributes' do
      payment = build(:payment)
      expect(payment).to be_valid
    end

    it 'is not valid without a transaction_id' do
      payment = build(:payment, transaction_id: nil)
      expect(payment).not_to be_valid
    end

    it 'is not valid with a duplicate transaction_id' do
      create(:payment, transaction_id: 'duplicate_id')
      payment = build(:payment, transaction_id: 'duplicate_id')
      expect(payment).not_to be_valid
    end

    it 'is not valid without a total_amount' do
      payment = build(:payment, total_amount: nil)
      expect(payment).not_to be_valid
    end

    describe 'transaction_date format' do
      it 'accepts MM/DD/YYYY dates used by manual admin entry' do
        payment = build(:payment, :manual, transaction_date: '08/16/2026')
        expect(payment).to be_valid
      end

      it 'accepts gateway-style timestamp strings that Date.parse can read' do
        payment = build(:payment, transaction_date: '202608161200')
        expect(payment).to be_valid
      end

      it 'rejects a non-date string' do
        payment = build(:payment, transaction_date: 'not-a-date')
        expect(payment).not_to be_valid
        expect(payment.errors[:transaction_date]).to include('must be a valid date')
      end

      it 'rejects an impossible calendar date' do
        payment = build(:payment, transaction_date: '02/30/2026')
        expect(payment).not_to be_valid
        expect(payment.errors[:transaction_date]).to include('must be a valid date')
      end
    end

    context 'when transaction_type is ManuallyEntered and account_type is present' do
      it 'is valid' do
        payment = build(:payment, :manual, account_type: 'scholarship')
        expect(payment).to be_valid
      end
    end

    context 'when transaction_type is ManuallyEntered and account_type is missing' do
      it 'is not valid' do
        payment = build(:payment, :manual, account_type: nil)
        expect(payment).not_to be_valid
        expect(payment.errors[:account_type]).to include("can't be blank")
      end
    end

    context 'when transaction_type is not ManuallyEntered' do
      it 'is valid without an account_type' do
        payment = build(:payment, transaction_type: 'Credit', account_type: nil)
        expect(payment).to be_valid
      end
    end

    context 'when transaction_type is ManuallyEntered' do
      it 'validates that total_amount is a decimal' do
        payment = build(:payment, transaction_type: 'ManuallyEntered', total_amount: 'not_a_number')
        expect(payment).not_to be_valid
        expect(payment.errors[:total_amount]).to include('must be decimal')
      end

      it 'validates that total_amount is positive' do
        payment = build(:payment, transaction_type: 'ManuallyEntered', total_amount: '-10.00')
        expect(payment).not_to be_valid
        expect(payment.errors[:total_amount]).to include('must be positive')
      end

      it 'converts the total_amount to cents before saving' do
        payment = create(:payment, transaction_type: 'ManuallyEntered', total_amount: '10.50')
        expect(payment.total_amount).to eq('1050.0')
      end
    end
  end

  describe 'associations' do
    it 'belongs to a user' do
      association = described_class.reflect_on_association(:user)
      expect(association.macro).to eq :belongs_to
    end

    it 'has many payment_gateway_callbacks' do
      association = described_class.reflect_on_association(:payment_gateway_callbacks)
      expect(association.macro).to eq :has_many
      expect(association.options[:dependent]).to eq :nullify
    end

    it 'is invalid without a user even though the schema allows a null user_id' do
      payment = build(:payment, user: nil)
      expect(payment).not_to be_valid
      expect(payment.errors[:user]).to include('must exist')
    end

    it 'can persist a null user_id when validations are skipped' do
      payment = create(:payment)
      payment.update_columns(user_id: nil)
      expect(payment.reload.user_id).to be_nil
    end
  end

  describe 'scopes' do
    describe '.current_conference_payments' do
      let(:current_year) { Time.current.year }

      before do
        allow(ApplicationSetting).to receive(:get_current_app_year).and_return(current_year)
      end

      it 'returns payments for the current conference year' do
        current_payment = create(:payment, conf_year: current_year)
        old_payment = create(:payment, conf_year: current_year - 1)

        expect(Payment.current_conference_payments).to include(current_payment)
        expect(Payment.current_conference_payments).not_to include(old_payment)
      end
    end
  end
end
