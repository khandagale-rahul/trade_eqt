require 'rails_helper'

RSpec.describe MarketData::Brokers::Zerodha::Websocket::EstablishConnection do
  let(:api_key) { 'test_api_key' }
  let(:access_token) { 'test_access_token' }

  subject { described_class.new(api_key, access_token) }

  describe '#initialize' do
    it 'sets api_key and access_token' do
      expect(subject.instance_variable_get(:@api_key)).to eq(api_key)
      expect(subject.instance_variable_get(:@access_token)).to eq(access_token)
    end

    it 'initializes empty subscribed_instruments' do
      expect(subject.subscribed_instruments).to eq([])
    end

    it 'initializes nil websocket' do
      expect(subject.ws).to be_nil
    end
  end

  describe '#on_connect' do
    it 'sets connect callback' do
      callback = -> { 'connected' }
      subject.on_connect(&callback)

      expect(subject.instance_variable_get(:@on_connect_callback)).to eq(callback)
    end
  end

  describe '#on_message' do
    it 'sets message callback' do
      callback = ->(data) { data }
      subject.on_message(&callback)

      expect(subject.instance_variable_get(:@on_message_callback)).to eq(callback)
    end
  end

  describe '#on_error' do
    it 'sets error callback' do
      callback = ->(error) { error }
      subject.on_error(&callback)

      expect(subject.instance_variable_get(:@on_error_callback)).to eq(callback)
    end
  end

  describe '#on_disconnect' do
    it 'sets disconnect callback' do
      callback = ->(event) { event }
      subject.on_disconnect(&callback)

      expect(subject.instance_variable_get(:@on_disconnect_callback)).to eq(callback)
    end
  end

  describe '#subscribe' do
    let(:ws_mock) { double('WebSocket') }
    let(:instruments) { [ 123456, 234567 ] }

    before do
      subject.instance_variable_set(:@ws, ws_mock)
      allow(ws_mock).to receive(:send)
    end

    it 'sends subscribe message' do
      expected_message = { a: 'mode', v: [ 'quote', instruments ] }.to_json

      expect(ws_mock).to receive(:send).with(expected_message)

      subject.subscribe(instruments, 'quote')
    end

    it 'adds instruments to subscribed list' do
      subject.subscribe(instruments, 'quote')

      expect(subject.subscribed_instruments).to include(123456, 234567)
    end

    it 'defaults mode to ltp' do
      expected_message = { a: 'mode', v: [ 'ltp', instruments ] }.to_json

      expect(ws_mock).to receive(:send).with(expected_message)

      subject.subscribe(instruments)
    end
  end

  describe '#unsubscribe' do
    let(:ws_mock) { double('WebSocket') }
    let(:instruments) { [ 123456, 234567 ] }

    before do
      subject.instance_variable_set(:@ws, ws_mock)
      subject.instance_variable_set(:@subscribed_instruments, [ 123456, 234567, 345678 ])
      allow(ws_mock).to receive(:send)
    end

    it 'sends unsubscribe message' do
      expected_message = { a: 'unsubscribe', v: instruments }.to_json

      expect(ws_mock).to receive(:send).with(expected_message)

      subject.unsubscribe(instruments)
    end

    it 'removes instruments from subscribed list' do
      subject.unsubscribe(instruments)

      expect(subject.subscribed_instruments).to eq([ 345678 ])
    end
  end

  describe '#change_mode' do
    let(:ws_mock) { double('WebSocket') }
    let(:instruments) { [ 123456 ] }

    before do
      subject.instance_variable_set(:@ws, ws_mock)
      allow(ws_mock).to receive(:send)
    end

    it 'sends mode change message' do
      expected_message = { a: 'mode', v: [ 'full', instruments ] }.to_json

      expect(ws_mock).to receive(:send).with(expected_message)

      subject.change_mode(instruments, 'full')
    end
  end

  describe '#close' do
    context 'when websocket exists' do
      let(:ws_mock) { double('WebSocket') }

      before do
        subject.instance_variable_set(:@ws, ws_mock)
      end

      it 'closes the websocket' do
        expect(ws_mock).to receive(:close)

        subject.close
      end
    end

    context 'when websocket is nil' do
      it 'does not raise error' do
        expect { subject.close }.not_to raise_error
      end
    end
  end
end
