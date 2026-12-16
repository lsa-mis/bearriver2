require 'rails_helper'

RSpec.describe Payments::GatewayReceiptRecorder, type: :service do
  let(:user) { create(:user) }
  let(:application) { create(:application, user: user) }
  let(:callback_params) do
    {
      'transactionType' => 'Credit',
      'transactionStatus' => '1',
      'transactionId' => 'service_txn_123',
      'transactionTotalAmount' => '10000',
      'transactionDate' => Time.current.strftime('%m/%d/%Y'),
      'transactionAcountType' => 'registration',
      'transactionResultCode' => '0',
      'transactionResultMessage' => 'Approved',
      'orderNumber' => "#{user.email.partition('@').first}-#{user.id}",
      'timestamp' => Time.current.to_i.to_s,
      'hash' => 'valid_hash'
    }
  end

  before do
    create(:application_setting, active_application: true, contest_year: Time.current.year)
    allow(ApplicationSetting).to receive(:get_current_app_year).and_return(Time.current.year)
    application
  end

  describe '#call' do
    it 'records a new payment and creates a recorded callback audit' do
      result = described_class.new(callback_params: callback_params).call

      expect(result.status).to eq(:recorded)
      expect(Payment.find_by(transaction_id: 'service_txn_123')).to be_present

      callback = PaymentGatewayCallback.order(:id).last
      expect(callback.processing_status).to eq('recorded')
      expect(callback.user_id).to eq(user.id)
      expect(callback.payment_id).to be_present
      expect(callback.transaction_id).to eq('service_txn_123')
    end

    it 'returns duplicate and creates duplicate callback audit when transaction already exists' do
      create(:payment, transaction_id: 'service_txn_123', user: user)

      result = described_class.new(callback_params: callback_params).call

      expect(result.status).to eq(:duplicate)
      callback = PaymentGatewayCallback.order(:id).last
      expect(callback.processing_status).to eq('duplicate')
      expect(callback.user_id).to eq(user.id)
      expect(callback.payment_id).to be_nil
    end

    it 'returns duplicate when uniqueness validation fails (stale exists? check)' do
      create(:payment, transaction_id: 'service_txn_123', user: user)
      allow(Payment).to receive(:exists?).with(transaction_id: 'service_txn_123').and_return(false)

      result = described_class.new(callback_params: callback_params).call

      expect(result.status).to eq(:duplicate)
      expect(PaymentGatewayCallback.order(:id).last.processing_status).to eq('duplicate')
    end

    it 'returns duplicate when insert raises RecordNotUnique (concurrent callbacks)' do
      allow_any_instance_of(Payment).to receive(:save).and_raise(ActiveRecord::RecordNotUnique.new('duplicate key'))

      result = described_class.new(callback_params: callback_params).call

      expect(result.status).to eq(:duplicate)
      expect(PaymentGatewayCallback.order(:id).last.processing_status).to eq('duplicate')
    end

    it 'returns forbidden and creates rejected callback audit when user cannot be resolved' do
      invalid_params = callback_params.merge('orderNumber' => 'missing-user-999999')

      result = described_class.new(callback_params: invalid_params).call

      expect(result.status).to eq(:forbidden)
      callback = PaymentGatewayCallback.order(:id).last
      expect(callback.processing_status).to eq('rejected')
      expect(callback.failure_reason).to eq('user_not_found')
      expect(callback.user_id).to be_nil
    end

    it 'returns forbidden when orderNumber does not match "<local>-<id>" format' do
      invalid_params = callback_params.merge('orderNumber' => 'not-valid')

      result = described_class.new(callback_params: invalid_params).call

      expect(result.status).to eq(:forbidden)
      expect(PaymentGatewayCallback.order(:id).last.failure_reason).to eq('invalid_order_number')
    end

    it 'returns forbidden when user id segment is not a positive integer' do
      invalid_params = callback_params.merge('orderNumber' => "#{user.email.partition('@').first}-0")

      result = described_class.new(callback_params: invalid_params).call

      expect(result.status).to eq(:forbidden)
      expect(PaymentGatewayCallback.order(:id).last.failure_reason).to eq('invalid_order_number')
    end

    it 'returns forbidden when email local part does not match orderNumber prefix' do
      invalid_params = callback_params.merge('orderNumber' => "wrongprefix-#{user.id}")

      result = described_class.new(callback_params: invalid_params).call

      expect(result.status).to eq(:forbidden)
      callback = PaymentGatewayCallback.order(:id).last
      expect(callback.failure_reason).to eq('order_number_mismatch')
      expect(callback.user_id).to be_nil
    end

    it 'records a payment when the user has no current application' do
      application.destroy!

      result = described_class.new(callback_params: callback_params).call

      expect(result.status).to eq(:recorded)
      expect(Payment.find_by(transaction_id: 'service_txn_123')).to be_present
      expect(PaymentGatewayCallback.order(:id).last.processing_status).to eq('recorded')
    end

    it 'accepts an orderNumber whose email local-part contains hyphens' do
      hyphen_user = create(:user, email: 'first-last@example.com')
      hyphen_params = callback_params.merge(
        'transactionId' => 'hyphen_txn_123',
        'orderNumber' => "first-last-#{hyphen_user.id}"
      )

      result = described_class.new(callback_params: hyphen_params).call

      expect(result.status).to eq(:recorded)
      expect(Payment.find_by(transaction_id: 'hyphen_txn_123').user_id).to eq(hyphen_user.id)
    end

    it 'returns error and writes an error callback when payment validations fail' do
      invalid_params = callback_params.merge('transactionTotalAmount' => nil)

      result = described_class.new(callback_params: invalid_params).call

      expect(result.status).to eq(:error)
      expect(Payment.find_by(transaction_id: 'service_txn_123')).to be_nil
      callback = PaymentGatewayCallback.order(:id).last
      expect(callback.processing_status).to eq('error')
      expect(callback.failure_reason).to be_present
    end

    it 'ignores a client conf_year and records the current conference year' do
      result = described_class.new(callback_params: callback_params.merge('conf_year' => '1999')).call

      expect(result.status).to eq(:recorded)
      expect(result.payment.conf_year).to eq(ApplicationSetting.get_current_app_year)
    end
  end
end
