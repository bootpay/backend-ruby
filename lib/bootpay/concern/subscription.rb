module Bootpay::Concern::Subscription
  extend ActiveSupport::Concern

  included do
    # 헤당 결제건의 빌링키 가져오기
    # Comment by Gosomi
    # Date: 2021-11-01
    def lookup_subscribe_billing_key(receipt_id)
      request(
        method: :get,
        uri:    "subscribe/billing_key/#{receipt_id}"
      )
    end

    # 빌링키로 결제 요청하기
    # 계좌자동이체(효성) 빌링키
    # - transfer_date: 배치(batch) 빌링키의 출금일 YYYY-MM-DD (필수, 내일부터 한 달 안). 실시간(realtime) 빌링키에는 보내지 않는다
    # - transfer_type: 선택. 보내면 빌링키의 출금 방식(billing_data.transfer_type)과 같아야 한다
    # - 배치 출금과 결과가 확정되지 않은 실시간 출금은 승인 대기(status 7)로 응답하고, 결과는 웹훅·결제 조회로 확인한다
    # Comment by ehowlsla
    # Date: 2024-05-29
    def request_subscribe_payment(wallet_key: nil, billing_key: nil, order_name:, price:, tax_free: 0, card_quota: '00', feedback_url: nil, content_type: nil,
                                  card_interest: nil, order_id:, items: [], user: {}, extra: {}, metadata: {},
                                  transfer_date: nil, transfer_type: nil)
      request(
        uri:     'subscribe/payment',
        payload: {
          wallet_key:    wallet_key,
          billing_key:   billing_key,
          metadata:      metadata,
          order_name:    order_name,
          price:         price,
          tax_free:      tax_free,
          card_quota:    card_quota,
          card_interest: card_interest,
          order_id:      order_id,
          items:         items,
          user:          user,
          extra:         extra,
          feedback_url:  feedback_url,
          content_type:  content_type,
          transfer_date: transfer_date,
          transfer_type: transfer_type
        }
      )
    end

    # 자동결제 예약
    # Comment by Gosomi
    # Date: 2022-04-21
    def subscribe_payment_reserve(billing_key:, reserve_execute_at:, order_name:, price:, tax_free: 0, items: nil, order_id:,
                                  metadata: {}, user: nil, feedback_url: nil, content_type: nil)
      request(
        uri:     'subscribe/payment/reserve',
        payload: {
          billing_key:        billing_key,
          reserve_execute_at: reserve_execute_at,
          order_name:         order_name,
          order_id:           order_id,
          metadata:           metadata,
          price:              price,
          tax_free:           tax_free,
          items:              items,
          user:               user,
          feedback_url:       feedback_url,
          content_type:       content_type
        }
      )
    end

    # 예약결제 조회 기능
    # Comment by Gosomi
    # Date: 2023-03-08
    def subscribe_payment_reserve_lookup(reserve_id)
      request(
        method: :get,
        uri:    "subscribe/payment/reserve/#{reserve_id}"
      )
    end

    # 자동결제 조회하기
    # Comment by Gosomi
    # Date: 2023-02-24
    def subscribe_lookup(reserve_id)
      request(
        method: :get,
        uri:    "subscribe/payment/reserve/#{reserve_id}"
      )
    end

    # 자동결제 예약 취소
    # Comment by Gosomi
    # Date: 2022-04-21
    def cancel_subscribe_reserve(reserve_id)
      request(
        method: :delete,
        uri:    "subscribe/payment/reserve/#{reserve_id}"
      )
    end

    # 빌링키를 강제로 만료한다
    # 계좌자동이체 빌링키는 PG(나이스·효성)에 등록된 회원도 함께 삭제된다
    # Comment by Gosomi
    # Date: 2021-11-04
    def destroy_billing_key(billing_key)
      request(
        method: :delete,
        uri:    "subscribe/billing_key/#{billing_key}"
      )
    end

    # 빌링키 발급받기
    # Comment by Gosomi
    # Date: 2021-11-04
    def request_subscribe_billing_key(pg:, order_name:, price: nil, tax_free: nil, subscription_id:, card_no:, card_pw:,
                                      card_identity_no:, card_expire_year:, card_expire_month:, extra: {}, user: {}, metadata: {})
      request(
        uri:     'request/subscribe',
        payload: {
          pg:                pg,
          order_name:        order_name,
          subscription_id:   subscription_id,
          price:             price,
          tax_free:          tax_free,
          card_no:           card_no,
          card_pw:           card_pw,
          card_identity_no:  card_identity_no,
          card_expire_year:  card_expire_year,
          card_expire_month: card_expire_month,
          extra:             extra,
          user:              user,
          metadata:          metadata
        }
      )
    end

    # 계좌자동이체 빌링키 발급 요청하기
    # 요청 후 납부자가 출금 동의(ARS 또는 효성 간편서면동의 URL next_redirect_url)를 마쳐야 publish_automatic_transfer_billing_key 로 발급된다
    # - identity_name: 예금주 실명 (개인명 또는 회사명). 예전 이름 username 도 받는다
    # - identity_no: 실명번호 (개인 생년월일 6자리, 법인 사업자등록번호 10자리)
    # - identity_type: 실명 구분 personal(개인) | corporate(법인). 비우면 실명번호 자릿수로 정한다 (10자리면 법인)
    # - auth_type: 비우면 PG 에 맞게 정해진다 (효성 간편서면동의, 그 외 ARS)
    # - transfer_type: 출금 방식 realtime(실시간이체) | batch(배치). 효성만 쓰고, 비우면 실시간
    # - automatic_transfer_user_id: PG 회원 ID (발급되면 빌링키가 된다). 비우면 부트페이가 만들고, 이미 쓰는 ID 면 거절된다
    # - 효성은 동의를 마친 납부자를 extra[:redirect_url] 로 보낸다 (receipt_id, event: done | pending | error)
    # - extra[:use_account_verification]: true 면 효성 동의를 만들기 전에 계좌번호·실명번호가 맞는지 효성에서 확인한다 (기본 false)
    #   맞지 않으면 2369, 효성 통신 실패 등으로 확인하지 못하면 2370 으로 응답한다. 효성 응답에 수수료(fee) 항목이 있다
    # Comment by GOSOMI
    # @date: 2024-01-26
    def request_subscribe_automatic_transfer_billing_key(pg:, order_name:, price: nil, tax_free: nil, subscription_id:,
                                                         extra: {}, user: {}, metadata: {}, auth_type: nil,
                                                         identity_name: nil, username: nil, identity_no:,
                                                         identity_type: nil, bank_name:, bank_account:,
                                                         cash_receipt_type: 1, cash_receipt_identity_no: nil, phone:,
                                                         transfer_type: nil, automatic_transfer_user_id: nil)
      request(
        uri:     'request/subscribe/automatic-transfer',
        payload: {
          pg:                         pg,
          order_name:                 order_name,
          subscription_id:            subscription_id,
          price:                      price,
          tax_free:                   tax_free,
          extra:                      extra,
          user:                       user,
          metadata:                   metadata,
          auth_type:                  auth_type,
          identity_name:              identity_name.presence || username,
          identity_no:                identity_no,
          identity_type:              identity_type,
          bank_name:                  bank_name,
          bank_account:               bank_account,
          cash_receipt_type:          cash_receipt_type,
          cash_receipt_identity_no:   cash_receipt_identity_no,
          phone:                      phone,
          transfer_type:              transfer_type,
          automatic_transfer_user_id: automatic_transfer_user_id
        }
      )
    end

    alias_method :request_subscribe_card_payment, :request_subscribe_payment

    # ARS나 본인인증 이후 빌링키 발급
    # 납부자가 아직 동의하지 않았거나 PG 회원 등록 중이면 SUBSCRIBE_AT_AUTHENTICATE_PENDING 으로 응답한다
    # 효성은 간편서면동의가 끝나고 효성 회원 상태가 신청완료일 때 발급한다
    # 배치CMS 는 신청 마감(12:00) 기준 처리일의 다음 영업일에 신청완료가 되므로, 그때까지는 SUBSCRIBE_AT_AUTHENTICATE_PENDING 으로 응답한다
    # Comment by GOSOMI
    # @date: 2024-01-26
    def publish_automatic_transfer_billing_key(receipt_id:)
      request(
        method:  :post,
        uri:     "request/subscribe/automatic-transfer/publish",
        payload: {
          receipt_id: receipt_id
        }
      )
    end

    # 계좌자동이체 요청건 조회 (PG 상태 동기화)
    # 발급 대기 건은 PG 에서 동의와 계좌 등록이 끝났으면 이때 발급된다. 발급된 건은 PG 회원 상태를 billing_data.member_status 로 돌려준다
    # 효성은 회원 상태가 신청완료일 때 발급한다. 배치CMS 는 동의 후 신청대기 → 신청완료까지 영업일 기준 하루 이상 걸리므로 이 API 로 다시 확인한다
    # Comment by GOSOMI
    # @date: 2026-12-01
    def lookup_automatic_transfer_billing_key(receipt_id)
      request(
        method: :get,
        uri:    "request/subscribe/automatic-transfer/#{receipt_id}"
      )
    end

    # 정기결제를 계속해서 진행한다
    # Comment by Gosomi
    # Date: 2022-01-18
    def request_subscribe_on_continue(receipt_id)
      request(
        method: :put,
        uri:    "request/subscribe/#{receipt_id}"
      )
    end

    def request_subscribe_automatic_transfer_on_continue(receipt_id)
      request(
        method: :put,
        uri:    "request/subscribe/automatic-transfer/#{receipt_id}"
      )
    end

    # 빌링키로 조회하는 기능을 만든다
    # Comment by GOSOMI
    # @date: 2023-09-14
    def lookup_billing_key(billing_key)
      request(
        method: :get,
        uri:    "billing_key/#{billing_key}"
      )
    end

    # 우선순위 빌링키 조회기능 추가
    # Comment by GOSOMI
    # @date: 2026-07-03
    def lookup_sequential_billing_key(widget_key:, billing_key:, user_id:)
      request(
        method: :get,
        uri:    "subscribe/sequential_billing_key/#{billing_key}?widget_key=#{widget_key}&user_id=#{user_id}"
      )
    end
  end
end