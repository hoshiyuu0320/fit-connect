/**
 * 特定商取引法に基づく表記ページ
 *
 * ※本文書はドラフトであり、公開前に弁護士等の専門家レビューを推奨します。
 *
 * ※所在地・電話番号は非公開とし、「請求があった場合、遅滞なく開示します」方式を採用
 *   （消費者庁の解釈に基づく個人事業主向けの記載方式）。請求を受けた場合は速やかに開示すること。
 */
import type { Metadata } from 'next';

export const metadata: Metadata = {
  title: '特定商取引法に基づく表記 | Pocket Buddy',
  description: 'Pocket Buddyの特定商取引法に基づく表記です。',
};

function Row({
  label,
  children,
}: {
  label: string;
  children: React.ReactNode;
}) {
  return (
    <div className="py-5 border-b border-[#E2E8F0] last:border-b-0 sm:grid sm:grid-cols-[200px_1fr] sm:gap-6">
      <dt className="text-sm font-semibold text-[#0F172A]">{label}</dt>
      <dd className="mt-1.5 sm:mt-0 text-sm leading-7 text-[#334155]">
        {children}
      </dd>
    </div>
  );
}

export default function TokushohoPage() {
  return (
    <article className="bg-white border border-[#E2E8F0] rounded-md px-6 py-10 sm:px-10 sm:py-12">
      <h1 className="text-2xl font-bold text-[#0F172A]">
        特定商取引法に基づく表記
      </h1>
      <p className="mt-2 text-xs text-[#94A3B8]">最終更新日: 2026年12月13日</p>

      <dl className="mt-8">
        <Row label="事業者名">
          ASTRAIDE ARC（星田優哉）
        </Row>

        <Row label="所在地">
          請求があった場合、遅滞なく開示します。開示を希望される場合は、下記のメールアドレスまでご連絡ください。
        </Row>

        <Row label="電話番号">
          請求があった場合、遅滞なく開示します。開示を希望される場合は、下記のメールアドレスまでご連絡ください。
        </Row>

        <Row label="メールアドレス">y.hoshida@astraide.com</Row>

        <Row label="販売価格">
          Proプラン（トレーナー向け）: 料金は別途定め、販売開始時に本ページに表示します（現在は販売開始前です）。なお、顧客向けモバイルアプリのご利用は無料であり、アプリ内での課金はありません。
        </Row>

        <Row label="商品代金以外の必要料金">
          なし（本サービスの利用に必要なインターネット通信費等は、お客様のご負担となります）
        </Row>

        <Row label="支払方法">クレジットカード決済（Stripe）</Row>

        <Row label="支払時期">申込時および毎月の更新日に課金されます。</Row>

        <Row label="サービスの提供時期">
          決済完了後、直ちにご利用いただけます。
        </Row>

        <Row label="解約・キャンセル">
          いつでも解約いただけます。解約後も次回更新日までサービスをご利用いただけます。なお、期間途中の解約による日割精算・返金は行いません。
        </Row>

        <Row label="動作環境">
          <ul className="list-disc pl-5 space-y-1">
            <li>
              Webアプリ: 最新版の主要ブラウザ（Google Chrome、Safari、Microsoft
              Edge、Firefox）を推奨
            </li>
            <li>
              モバイルアプリ（顧客向け）: iOS／Android（対応バージョンは各アプリストアの記載をご確認ください）
            </li>
          </ul>
        </Row>
      </dl>
    </article>
  );
}
