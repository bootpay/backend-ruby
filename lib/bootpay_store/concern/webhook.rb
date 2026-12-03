module BootpayStore::Concern::Webhook
  extend ActiveSupport::Concern

  # 커머스 웹훅(서명) 이벤트 — commerce_webhook_update 의 events 에 이름 또는 코드로 넣는다
  COMMERCE_WEBHOOK_EVENT_ORDER_CREATED    = 'order.created'    # 500 주문 접수(처음 한 번)
  COMMERCE_WEBHOOK_EVENT_ORDER_PAID       = 'order.paid'       # 501 결제 완료(무통장은 입금 확인)
  COMMERCE_WEBHOOK_EVENT_SHIPMENT_UPDATED = 'shipment.updated' # 510 배송중 · 배송완료
  COMMERCE_WEBHOOK_EVENT_CLAIM_REQUESTED  = 'claim.requested'  # 520 반품 · 교환 신청
  COMMERCE_WEBHOOK_EVENT_CLAIM_UPDATED    = 'claim.updated'    # 521 반품 · 교환 단계 · 송장 · 처리 결과 변경

  included do
    # 테스트 웹훅을 발송한다 (POST /v1/test-webhooks)
    # @comment_by Claude (alfred)
    # @date: 26-03-05
    def send_test_webhook(header_content_type: nil)
      request(
        uri:     'webhook/test',
        payload: {
          header_content_type: header_content_type
        }.compact
      )
    end

    # 커머스 웹훅(서명) — 주문 접수 · 결제 · 배송 · 반품/교환을 서명(HMAC-SHA256) 붙여 받는 주소 (/v1/webhook/commerce)
    # 옛 주문 · 구독 웹훅과 따로 나간다. 전부 supervisor scope.
    # 이벤트 이름은 BootpayStore::Concern::Webhook::COMMERCE_WEBHOOK_EVENT_*
    # @comment_by ehowlsla
    # @date: 26-12-03

    # 설정 조회 — 비밀값은 앞부분만 (GET /v1/webhook/commerce)
    def commerce_webhook(idempotency_key: nil)
      request(uri: 'webhook/commerce', method: :get, headers: commerce_webhook_headers(idempotency_key))
    end

    # 설정 저장 — 보낸 것만 바뀐다 (PUT /v1/webhook/commerce)
    # events 는 이름(order.paid) 또는 코드(501) 배열, 빈 배열이면 전부
    def commerce_webhook_update(url: nil, events: nil, enabled: nil, retry_count: nil, idempotency_key: nil)
      request(
        uri:     'webhook/commerce',
        method:  :put,
        headers: commerce_webhook_headers(idempotency_key),
        payload: { url: url, events: events, enabled: enabled, retry_count: retry_count }.compact
      )
    end

    # 서명 비밀값 재발급 (POST /v1/webhook/commerce/secret)
    def commerce_webhook_secret_rotate(idempotency_key: nil)
      request(uri: 'webhook/commerce/secret', method: :post, headers: commerce_webhook_headers(idempotency_key), payload: {})
    end

    # 지금 비밀값 보기 — 바꾸지 않는다 (POST /v1/webhook/commerce/secret, reveal=true)
    def commerce_webhook_secret_reveal(idempotency_key: nil)
      request(uri: 'webhook/commerce/secret', method: :post, headers: commerce_webhook_headers(idempotency_key), payload: { reveal: true })
    end

    # 전송 내역 (GET /v1/webhook/commerce/deliveries)
    def commerce_webhook_deliveries(page: nil, per: nil, idempotency_key: nil)
      request(
        uri:     'webhook/commerce/deliveries',
        method:  :get,
        headers: commerce_webhook_headers(idempotency_key),
        params:  { page: page, per: per }.compact
      )
    end

    # 시험 발송 — 저장된 주소로 본문에 test: true 를 붙여 보낸다. event 생략하면 order.paid (POST /v1/webhook/commerce/test)
    def commerce_webhook_test(event: nil, idempotency_key: nil)
      request(uri: 'webhook/commerce/test', method: :post, headers: commerce_webhook_headers(idempotency_key), payload: { event: event }.compact)
    end

    private

    def commerce_webhook_headers(idempotency_key)
      {
        'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
        'Bootpay-Role'    => 'supervisor'
      }
    end
  end
end
