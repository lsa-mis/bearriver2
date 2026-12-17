# frozen_string_literal: true

# Fake Nelnet credentials so payment URL specs do not need RAILS_MASTER_KEY.
module NelnetCredentialsStub
  NELNET_SERVICE_STUB = {
    SERVICE_SELECTOR: 'QA',
    DEVELOPMENT_KEY: 'test_development_key',
    DEVELOPMENT_URL: 'https://nelnet-dev.example.test',
    PRODUCTION_KEY: 'test_production_key',
    PRODUCTION_URL: 'https://nelnet-prod.example.test'
  }.freeze

  def stub_nelnet_service(overrides = {})
    allow(Rails.application.credentials).to receive(:NELNET_SERVICE).and_return(
      NELNET_SERVICE_STUB.merge(overrides)
    )
  end
end

RSpec.configure do |config|
  config.include NelnetCredentialsStub
end
