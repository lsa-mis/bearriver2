# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PaymentsHelper, type: :helper do
  describe '#format_total_payment' do
    it 'formats a cent amount as currency' do
      payment = build(:payment, total_amount: '1050')
      expect(helper.format_total_payment(payment)).to eq('$10.50')
    end
  end
end
