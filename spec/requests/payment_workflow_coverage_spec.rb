# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Payment workflow coverage', type: :request, real_application_settings: true, no_application_mock: true, no_models_mock: true do
  before { ApplicationSetting.delete_all }

  let(:user) { create(:user, email: "payer-#{SecureRandom.hex(4)}@example.com") }
  let!(:lodging) { create(:lodging, description: 'Standard', cost: 100.0) }
  let(:partner_registration) { create(:partner_registration, cost: 75.0) }
  let!(:application_setting) do
    create(
      :application_setting,
      active_application: true,
      contest_year: Time.current.year,
      allow_payments: true,
      registration_fee: 50.0,
      subscription_cost: 25,
      payments_directions: 'Payment instructions',
      opendate: 1.month.ago,
      application_open_period: 48
    )
  end
  let!(:application) do
    create(
      :application,
      user: user,
      email: user.email,
      email_confirmation: user.email,
      conf_year: application_setting.contest_year,
      lodging_selection: lodging.description,
      partner_registration: partner_registration,
      offer_status: 'registration_accepted',
      subscription: false
    )
  end

  def create_settled_payment(amount_cents: '3000')
    create(
      :payment,
      :current_conference,
      user: user,
      transaction_status: '1',
      total_amount: amount_cents,
      transaction_date: Time.current.strftime('%Y%m%d%H%M'),
      conf_year: application_setting.contest_year
    )
  end

  describe 'GET /payment_show' do
    before { sign_in user }

    it 'hides the pay form and still lists receipts when payments are closed' do
      application_setting.update!(allow_payments: false)
      payment = create_settled_payment

      get all_payments_path

      expect(response).to be_successful
      expect(response.body).to include('Your Payment Receipts')
      expect(response.body).to include(payment.transaction_id)
      expect(response.body).not_to include('Pay Now')
      expect(response.body).not_to include('Subscribe to Michigan Quarterly Review')
    end

    it 'raises when the user has a payment and no current application' do
      create_settled_payment
      application.destroy!

      expect { get all_payments_path }.to raise_error(NoMethodError)
    end
  end

  describe 'subscription round-trip from the receipts page' do
    before do
      sign_in user
      create_settled_payment
    end

    it 'adds a subscription and returns to payment_show with the higher cost' do
      get subscription_path
      expect(response).to be_successful
      expect(response.body).to include('Michigan Quarterly Review Subscription')

      patch application_path(application), params: {
        application: { subscription: '1' },
        update_subscription: 'update'
      }

      expect(response).to redirect_to(all_payments_path)
      follow_redirect!
      expect(response).to be_successful
      expect(application.reload.subscription).to eq(true)
      expect(response.body).to include('Mqr subscription')
    end
  end

  describe 'unsettled gateway payment' do
    before { sign_in user }

    it 'treats the user as paid-up for receipts and conference-closed while paid total stays zero' do
      create(
        :payment,
        :current_conference,
        user: user,
        transaction_status: '0',
        total_amount: '5000',
        transaction_date: Time.current.strftime('%Y%m%d%H%M'),
        conf_year: application_setting.contest_year,
        result_message: 'Declined'
      )

      get all_payments_path
      expect(response).to be_successful
      expect(response.body).to include('Your Payment Receipts')
      expect(response.body).to include('Amount paid')
      expect(response.body).to include('$0.00')
      expect(response.body).to include('border-danger')

      get conference_closed_path
      expect(response).to be_successful
      expect(response.body).not_to include('Pay the Application Fee')
      expect(response.body).to include("You may use the links in the 'Your Details' box")
    end
  end

  describe 'conference-closed fee button checkout' do
    before do
      sign_in user
      application.update!(offer_status: 'registration_offered')
      stub_nelnet_service
    end

    it 'posts the registration fee into make_payment' do
      get conference_closed_path
      expect(response.body).to include('Pay the Application Fee')
      expect(response.body).to include('make_payment')

      post make_payment_path, params: { amount: application_setting.registration_fee }

      expect(response).to be_redirect
      expect(response.location).to include('https://nelnet-dev.example.test')
      expect(response.location).to include('amountDue=5000')
    end
  end

  describe 'make_payment while payments are closed' do
    before do
      sign_in user
      application_setting.update!(allow_payments: false)
      stub_nelnet_service
    end

    it 'still accepts a direct checkout request' do
      post make_payment_path, params: { amount: '50' }

      expect(response).to be_redirect
      expect(response.location).to include('amountDue=5000')
    end
  end
end
