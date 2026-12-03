module BootpayStore::Concern::Order
  extend ActiveSupport::Concern

  included do
    # 주문 목록을 조회한다
    # Comment by GOSOMI
    # @date: 2025-06-19
    # @date: 26-08-14 limit 인자 추가.
    #   서버가 limit 을 20 으로 하드코딩하고 있었는데 params[:limit] 수용(기본 20 · 최대 50)으로 바뀌었다.
    #   50 초과를 보내도 서버가 50 으로 클램프한다.
    #   ⚠️ 날짜 키는 search_date_from/to. 서버는 css_at/cse_at 도 별칭으로 받지만 SDK 는 정식 키만 쓴다.
    # @date: 26-08-26 order_subscription_ids·subscription_billing_type 인자 추가.
    #   둘 다 서버(#index)가 읽고 있었는데 SDK 에 인자가 없어 구독 계약별·결제유형별 필터를 못 걸었다.
    #   order_subscription_ids 는 서버가 콤마 문자열과 배열을 모두 받으므로 status 와 같이 콤마로 join 한다.
    #   같은 날, 값이 비었을 때 status=&payment_status= 를 실어 보내던 것도 정리했다(서버는 무시했지만 노이즈).
    # @date: 26-12-03 progress_status · claim_status(숫자 배열, 콤마) · use_delivery(true/false) 필터 추가
    def orders(status: [], payment_status: [], keyword: nil, page: 1, limit: 20, cs_type: nil,
               search_date_from: nil, search_date_to: nil,
               user_id: nil, user_group_id: nil, order_subscription_ids: [],
               subscription_billing_type: nil, progress_status: [], claim_status: [], use_delivery: nil,
               idempotency_key: nil)
      request(
        uri:     'orders',
        method:  :get,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'user'
        },
        params:
                 order_list_params(
                   status: status, payment_status: payment_status, keyword: keyword, cs_type: cs_type,
                   search_date_from: search_date_from, search_date_to: search_date_to, page: page, limit: limit,
                   user_group_id: user_group_id, order_subscription_ids: order_subscription_ids,
                   subscription_billing_type: subscription_billing_type, progress_status: progress_status,
                   claim_status: claim_status, use_delivery: use_delivery
                 ).merge(user_id: user_id).compact
      )
    end

    # 주문 CSV 내려받기 (GET /v1/orders/export) — 목록과 같은 조건으로 한 쪽(기본 · 최대 500건)
    # 가맹점 서버 전용 · 몰 전체라 supervisor:order_list 권한이 필요하다. 회원 조건은 쓰지 않는다.
    # 성공 시 data 는 { body: CSV 원문(UTF-8 BOM), content_type:, headers: } — 쪽 정보는
    # headers 의 x-total-count · x-page · x-limit, 다음 쪽이 있으면 x-next-page
    # @comment_by ehowlsla
    # @date: 26-12-03
    def order_export(status: [], payment_status: [], keyword: nil, page: nil, limit: nil, cs_type: nil,
                     search_date_from: nil, search_date_to: nil, user_group_id: nil, order_subscription_ids: [],
                     subscription_billing_type: nil, progress_status: [], claim_status: [], use_delivery: nil,
                     idempotency_key: nil)
      request_raw(
        uri:     'orders/export',
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'supervisor'
        },
        params:  order_list_params(
                   status: status, payment_status: payment_status, keyword: keyword, cs_type: cs_type,
                   search_date_from: search_date_from, search_date_to: search_date_to, page: page, limit: limit,
                   user_group_id: user_group_id, order_subscription_ids: order_subscription_ids,
                   subscription_billing_type: subscription_billing_type, progress_status: progress_status,
                   claim_status: claim_status, use_delivery: use_delivery
                 ).compact
      )
    end

    # 결제일 기준 매출 · 주문 통계 (GET /v1/orders/summary) — from · to(YYYY-MM-DD) · unit(day · month)
    # 가맹점 서버 전용 · supervisor:order_list
    # @comment_by ehowlsla
    # @date: 26-12-03
    def order_summary(from: nil, to: nil, unit: nil, idempotency_key: nil)
      request(
        uri:     'orders/summary',
        method:  :get,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'supervisor'
        },
        params:  { from: from, to: to, unit: unit }.compact
      )
    end

    # 여러 주문 발송처리 (PUT /v1/order-purchases) — 줄마다 따로 처리하고 줄별 결과를 돌려준다. 한 번에 100줄까지
    # purchases: [{ order_purchase_number:, status:, delivery_company_code:, tracking_number:, delivery_type:, chosen_product_option_id: }]
    # 응답 data: { total, success_count, failure_count, list: [{ ..., success, error_code }] }
    # @comment_by ehowlsla
    # @date: 26-12-03
    def order_purchases_bulk_update(purchases:, idempotency_key: nil)
      request(
        uri:     'order-purchases',
        method:  :put,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'user'
        },
        payload: { purchases: purchases }
      )
    end

    # 택배사 코드 목록 (GET /v1/delivery-companies) — 발송처리 delivery_company_code · 클레임 carrier_code 로 보낼 값
    # trackable: true 면 배송 추적이 붙는 택배사만, false 면 안 붙는 택배사만
    # @comment_by ehowlsla
    # @date: 26-12-03
    def delivery_companies(trackable: nil, idempotency_key: nil)
      request(
        uri:     'delivery-companies',
        method:  :get,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'user'
        },
        params:  { trackable: trackable.nil? ? nil : trackable.to_s }.compact
      )
    end

    # 주문 상세를 조회한다
    def order_detail(order_number:, idempotency_key: nil)
      request(
        uri:     "orders/#{order_number}",
        method:  :get,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'user'
        }
      )
    end

    # 주문 결제 승인
    # Comment by GOSOMI
    # @date: 2025-10-28
    def order_confirm(order_number:, idempotency_key: nil)
      request(
        uri:     'order/confirm',
        method:  :post,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'user'
        },
        payload: {
          order_number: order_number
        }
      )
    end

    # 월별 주문 (GET /v1/orders/month)
    # @comment_by Claude (alfred)
    # @date: 26-11-13
    def order_month(user_group_id: nil, search_date: nil, user_jwt: nil, idempotency_key: nil)
      request(
        uri:     'orders/month',
        method:  :get,
        headers: {
          'Idempotency-Key'  => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'     => 'user',
          'Bootpay-User-JWT' => user_jwt
        }.compact,
        params:  {
                   user_group_id: user_group_id,
                   search_date:   search_date
                 }.compact
      )
    end

    # 주문 발주 목록 (GET /v1/orders/:order_number/purchases)
    # @comment_by Claude (alfred)
    # @date: 26-11-13
    # 회원을 지정하면 서버는 해당 회원의 주문만 연다
    def order_purchases(order_number:, user_id: nil, login_id: nil, user_jwt: nil, idempotency_key: nil)
      request(
        uri:     "orders/#{order_number}/purchases",
        method:  :get,
        headers: {
          'Idempotency-Key'  => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'     => 'user',
          'Bootpay-User-JWT' => user_jwt
        }.compact,
        params:  {
                   user_id:  user_id,
                   login_id: login_id
                 }.compact
      )
    end

    # 주문 발주 수정 (PUT /v1/orders/:order_number/purchases)
    # @comment_by Claude (alfred)
    # @date: 26-11-13
    # purchases: [{ order_purchase_number:, status:, chosen_product_option_id:, delivery_type:,
    #               delivery_company_code:, tracking_number: }, ...]
    def order_purchases_update(order_number:, purchases:, idempotency_key: nil)
      request(
        uri:     "orders/#{order_number}/purchases",
        method:  :put,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'user'
        },
        payload: { purchases: purchases }
      )
    end

    private

    # 주문 목록 · 내려받기 공통 쿼리 — 배열은 콤마로 join, 빈 값은 뺀다
    def order_list_params(status:, payment_status:, keyword:, cs_type:, search_date_from:, search_date_to:, page:, limit:,
                          user_group_id:, order_subscription_ids:, subscription_billing_type:, progress_status:,
                          claim_status:, use_delivery:)
      {
        status:                    Array(status).join(',').presence,
        payment_status:            Array(payment_status).join(',').presence,
        keyword:                   keyword,
        cs_type:                   cs_type,
        search_date_from:          search_date_from,
        search_date_to:            search_date_to,
        page:                      page,
        limit:                     limit,
        user_group_id:             user_group_id,
        order_subscription_ids:    Array(order_subscription_ids).join(',').presence,
        subscription_billing_type: subscription_billing_type,
        progress_status:           Array(progress_status).join(',').presence,
        claim_status:              Array(claim_status).join(',').presence,
        use_delivery:              use_delivery.nil? ? nil : use_delivery.to_s
      }
    end
  end
end
