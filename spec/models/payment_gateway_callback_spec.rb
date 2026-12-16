require 'rails_helper'

RSpec.describe PaymentGatewayCallback, type: :model do
  describe 'validations' do
    it 'is valid with valid attributes' do
      callback = build(:payment_gateway_callback)
      expect(callback).to be_valid
    end

    it 'is invalid with unsupported processing_status' do
      callback = build(:payment_gateway_callback, processing_status: 'unknown_status')
      expect(callback).not_to be_valid
      expect(callback.errors[:processing_status]).to include('is not included in the list')
    end

    it 'is invalid without an event_type' do
      callback = build(:payment_gateway_callback, event_type: nil)
      expect(callback).not_to be_valid
      expect(callback.errors[:event_type]).to include("can't be blank")
    end

    it 'is invalid without a payload' do
      callback = build(:payment_gateway_callback, payload: {})
      expect(callback).not_to be_valid
      expect(callback.errors[:payload]).to include("can't be blank")
    end
  end

  describe 'associations' do
    it 'belongs to an optional user and payment' do
      user_association = described_class.reflect_on_association(:user)
      payment_association = described_class.reflect_on_association(:payment)

      expect(user_association.macro).to eq :belongs_to
      expect(user_association.options[:optional]).to eq true
      expect(payment_association.macro).to eq :belongs_to
      expect(payment_association.options[:optional]).to eq true
    end

    it 'is valid without a user or payment' do
      callback = build(:payment_gateway_callback, user: nil, payment: nil)
      expect(callback).to be_valid
    end
  end
end
