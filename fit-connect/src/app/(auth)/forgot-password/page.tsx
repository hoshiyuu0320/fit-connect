"use client"

import { useState } from "react"
import Link from "next/link"
import { requestPasswordResetEmail } from '@/lib/auth/passwordReset';

const inputClassName =
    "w-full h-10 bg-white border border-[#E2E8F0] rounded-md px-3 py-2 text-sm text-[#0F172A] placeholder:text-[#94A3B8] focus:outline-none focus:border-[#14B8A6] focus:ring-2 focus:ring-[#14B8A6]/10 transition-colors"

export default function ForgotPasswordPage() {
    const [email, setEmail] = useState("")
    const [sending, setSending] = useState(false)
    const [sent, setSent] = useState(false)
    const [error, setError] = useState<string | null>(null)

    const handleSubmit = async (e: React.FormEvent<HTMLFormElement>) => {
        e.preventDefault()
        if (sending) return
        const trimmed = email.trim()
        if (!trimmed) {
            setError('メールアドレスを入力してください')
            return
        }
        setError(null)
        setSending(true)
        const errorMessage = await requestPasswordResetEmail(trimmed)
        setSending(false)
        if (errorMessage) {
            setError(errorMessage)
            return
        }
        setSent(true)
    }

    return (
        <main className="flex flex-col items-center justify-center min-h-screen bg-[#F8FAFC] px-4">
            <div className="w-full max-w-md">
                {/* Logo */}
                <div className="text-center mb-8">
                    <span className="text-[#0F172A] text-xl font-bold tracking-tight">Pocket Buddy Studio</span>
                </div>

                {/* Card */}
                <div className="bg-white border border-[#E2E8F0] rounded-md p-8">
                    {sent ? (
                        <div>
                            <h1 className="text-[#0F172A] text-xl font-bold mb-2">メールを確認してください</h1>
                            <p className="text-[#475569] text-sm leading-relaxed" role="status">
                                <span className="font-medium text-[#0F172A] break-all">{email.trim()}</span>
                                {' '}が登録されている場合、パスワード再設定用のリンクを送信しました。メール内のリンクから新しいパスワードを設定してください。
                            </p>
                            <ul className="mt-6 space-y-2 text-sm text-[#475569] list-disc pl-5">
                                <li>メールが届かない場合は、迷惑メールフォルダもご確認ください。</li>
                                <li>リンクには有効期限があります。期限が切れた場合は、もう一度送信してください。</li>
                            </ul>
                            <button
                                type="button"
                                onClick={() => setSent(false)}
                                className="mt-8 w-full h-11 bg-white border border-[#E2E8F0] rounded-md text-sm font-medium text-[#0F172A] hover:bg-[#F8FAFC] transition-colors cursor-pointer"
                            >
                                別のメールアドレスで再送信
                            </button>
                        </div>
                    ) : (
                        <>
                            <h1 className="text-[#0F172A] text-xl font-bold mb-2">パスワードの再設定</h1>
                            <p className="text-[#475569] text-sm mb-8">
                                ご登録のメールアドレスを入力してください。パスワード再設定用のリンクをお送りします。
                            </p>

                            <form onSubmit={handleSubmit} className="space-y-5" noValidate>
                                <div className="space-y-1.5">
                                    <label
                                        htmlFor="email"
                                        className="block text-sm font-medium text-[#0F172A]"
                                    >
                                        メールアドレス
                                    </label>
                                    <input
                                        type="email"
                                        id="email"
                                        autoComplete="email"
                                        placeholder="example@mail.com"
                                        value={email}
                                        onChange={(e) => setEmail(e.target.value)}
                                        aria-invalid={error ? true : undefined}
                                        aria-describedby={error ? "forgot-password-error" : undefined}
                                        className={inputClassName}
                                    />
                                </div>

                                {error && (
                                    <p id="forgot-password-error" role="alert" className="text-sm text-[#DC2626]">
                                        {error}
                                    </p>
                                )}

                                <button
                                    type="submit"
                                    disabled={sending}
                                    className="w-full h-11 bg-[#14B8A6] hover:bg-[#0D9488] text-white text-sm font-semibold rounded-md transition-colors cursor-pointer disabled:opacity-60 disabled:cursor-not-allowed disabled:hover:bg-[#14B8A6]"
                                >
                                    {sending ? '送信中...' : '再設定メールを送信'}
                                </button>
                            </form>
                        </>
                    )}
                </div>

                {/* Back to login */}
                <div className="mt-6 text-center">
                    <Link
                        href="/login"
                        className="text-sm font-medium text-[#14B8A6] hover:text-[#0D9488] transition-colors"
                    >
                        ログイン画面に戻る
                    </Link>
                </div>
            </div>
        </main>
    );
}
