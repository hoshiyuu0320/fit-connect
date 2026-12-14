"use client"

import { useEffect, useRef, useState } from "react"
import Link from "next/link"
import { Eye, EyeOff, CheckCircle2, AlertCircle } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import {
    LINK_INVALID_MESSAGE,
    MIN_PASSWORD_LENGTH,
    mapResetError,
    parseRecoveryParams,
    validateNewPassword,
} from '@/lib/auth/passwordReset';

type Status = 'verifying' | 'ready' | 'success' | 'invalid'

/**
 * 同一ブラウザの PKCE リンクの場合、Supabase クライアントが初期化時に ?code= を自動交換し、
 * ページのマウント前に PASSWORD_RECOVERY イベントを発火することがある。
 * 取りこぼさないようモジュール読み込み時点で購読しておく。
 */
let recoveryEventSeen = false
if (typeof window !== 'undefined') {
    supabase.auth.onAuthStateChange((event) => {
        if (event === 'PASSWORD_RECOVERY') recoveryEventSeen = true
    })
}

const inputClassName =
    "w-full h-10 bg-white border border-[#E2E8F0] rounded-md pl-3 pr-10 py-2 text-sm text-[#0F172A] placeholder:text-[#94A3B8] focus:outline-none focus:border-[#14B8A6] focus:ring-2 focus:ring-[#14B8A6]/10 transition-colors"

function stripAuthParamsFromUrl() {
    window.history.replaceState(window.history.state, '', window.location.pathname)
}

type PasswordFieldProps = {
    id: string
    label: string
    value: string
    onChange: (value: string) => void
    visible: boolean
    onToggleVisible: () => void
    autoComplete: string
    describedBy?: string
    invalid?: boolean
}

function PasswordField({ id, label, value, onChange, visible, onToggleVisible, autoComplete, describedBy, invalid }: PasswordFieldProps) {
    return (
        <div className="space-y-1.5">
            <label htmlFor={id} className="block text-sm font-medium text-[#0F172A]">
                {label}
            </label>
            <div className="relative">
                <input
                    id={id}
                    type={visible ? 'text' : 'password'}
                    autoComplete={autoComplete}
                    value={value}
                    onChange={(e) => onChange(e.target.value)}
                    aria-describedby={describedBy}
                    aria-invalid={invalid ? true : undefined}
                    className={inputClassName}
                />
                <button
                    type="button"
                    onClick={onToggleVisible}
                    aria-label={visible ? `${label}を隠す` : `${label}を表示`}
                    aria-pressed={visible}
                    aria-controls={id}
                    className="absolute inset-y-0 right-0 flex items-center justify-center w-10 text-[#94A3B8] hover:text-[#475569] transition-colors cursor-pointer rounded-md focus:outline-none focus-visible:ring-2 focus-visible:ring-[#14B8A6]/40"
                >
                    {visible ? <EyeOff className="w-4 h-4" aria-hidden="true" /> : <Eye className="w-4 h-4" aria-hidden="true" />}
                </button>
            </div>
        </div>
    )
}

export default function ResetPasswordPage() {
    const [status, setStatus] = useState<Status>('verifying')
    const [invalidMessage, setInvalidMessage] = useState(LINK_INVALID_MESSAGE)
    const [password, setPassword] = useState("")
    const [confirm, setConfirm] = useState("")
    const [showPassword, setShowPassword] = useState(false)
    const [showConfirm, setShowConfirm] = useState(false)
    const [submitting, setSubmitting] = useState(false)
    const [formError, setFormError] = useState<string | null>(null)
    const startedRef = useRef(false)

    useEffect(() => {
        // React StrictMode の二重実行でトークン/コードを2回消費しないようにする。
        // StrictMode の再マウントでは ref と state が保持されるため、1回目の非同期結果がそのまま反映される。
        if (startedRef.current) return
        startedRef.current = true

        const params = parseRecoveryParams(window.location.hash, window.location.search)
        if (params.kind !== 'none') {
            // トークン類を URL（履歴）に残さない
            stripAuthParamsFromUrl()
        }

        const markInvalid = (message: string = LINK_INVALID_MESSAGE) => {
            setInvalidMessage(message)
            setStatus('invalid')
        }
        const markReady = () => setStatus('ready')

        // 初期化時に自動交換された場合のリカバリセッションがあるか
        const hasRecoverySession = async () => {
            const { data } = await supabase.auth.getSession()
            // PASSWORD_RECOVERY は初期化完了後に setTimeout(0) で通知されるため1tick待つ
            await new Promise((resolve) => setTimeout(resolve, 0))
            return recoveryEventSeen && Boolean(data.session)
        }

        const verify = async () => {
            try {
                switch (params.kind) {
                    case 'error':
                        markInvalid(mapResetError(params.errorCode))
                        return
                    case 'tokens': {
                        const { error } = await supabase.auth.setSession({
                            access_token: params.accessToken,
                            refresh_token: params.refreshToken,
                        })
                        if (error) markInvalid(mapResetError(error))
                        else markReady()
                        return
                    }
                    case 'code': {
                        const { error } = await supabase.auth.exchangeCodeForSession(params.code)
                        if (!error) {
                            markReady()
                            return
                        }
                        // クライアントが初期化時にすでにコードを交換済みの場合はセッションがある
                        if (await hasRecoverySession()) markReady()
                        else markInvalid(mapResetError(error))
                        return
                    }
                    case 'token_hash': {
                        const { error } = await supabase.auth.verifyOtp({
                            type: 'recovery',
                            token_hash: params.tokenHash,
                        })
                        if (error) markInvalid(mapResetError(error))
                        else markReady()
                        return
                    }
                    case 'none':
                        if (await hasRecoverySession()) markReady()
                        else markInvalid()
                        return
                }
            } catch {
                markInvalid()
            }
        }

        void verify()
    }, [])

    const handleSubmit = async (e: React.FormEvent<HTMLFormElement>) => {
        e.preventDefault()
        if (submitting) return
        const validationError = validateNewPassword(password, confirm)
        if (validationError) {
            setFormError(validationError)
            return
        }
        setFormError(null)
        setSubmitting(true)
        try {
            const { error } = await supabase.auth.updateUser({ password })
            if (error) {
                setFormError(mapResetError(error))
                return
            }
            await supabase.auth.signOut({ scope: 'local' })
            setPassword("")
            setConfirm("")
            setStatus('success')
        } catch {
            setFormError(mapResetError(null))
        } finally {
            setSubmitting(false)
        }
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
                    {status === 'verifying' && (
                        <div role="status" aria-live="polite" className="flex flex-col items-center py-6">
                            <span
                                className="w-6 h-6 border-2 border-[#E2E8F0] border-t-[#14B8A6] rounded-full animate-spin motion-reduce:animate-none"
                                aria-hidden="true"
                            />
                            <p className="mt-4 text-sm text-[#475569]">リンクを確認しています...</p>
                        </div>
                    )}

                    {status === 'invalid' && (
                        <div>
                            <div className="flex items-center gap-2 mb-2">
                                <AlertCircle className="w-5 h-5 text-[#DC2626] shrink-0" aria-hidden="true" />
                                <h1 className="text-[#0F172A] text-xl font-bold">リンクが無効です</h1>
                            </div>
                            <p role="alert" className="text-[#475569] text-sm leading-relaxed">
                                {invalidMessage}
                            </p>
                            <Link
                                href="/forgot-password"
                                className="mt-8 w-full h-11 flex items-center justify-center bg-[#14B8A6] hover:bg-[#0D9488] text-white text-sm font-semibold rounded-md transition-colors"
                            >
                                再設定メールを再送信する
                            </Link>
                        </div>
                    )}

                    {status === 'ready' && (
                        <>
                            <h1 className="text-[#0F172A] text-xl font-bold mb-2">新しいパスワードを設定</h1>
                            <p className="text-[#475569] text-sm mb-8">新しいパスワードを入力してください</p>

                            <form onSubmit={handleSubmit} className="space-y-5" noValidate>
                                <div className="space-y-1.5">
                                    <PasswordField
                                        id="new-password"
                                        label="新しいパスワード"
                                        value={password}
                                        onChange={setPassword}
                                        visible={showPassword}
                                        onToggleVisible={() => setShowPassword((v) => !v)}
                                        autoComplete="new-password"
                                        describedBy="new-password-help"
                                        invalid={Boolean(formError)}
                                    />
                                    <p id="new-password-help" className="text-xs text-[#94A3B8]">
                                        {MIN_PASSWORD_LENGTH}文字以上で入力してください
                                    </p>
                                </div>

                                <PasswordField
                                    id="confirm-password"
                                    label="新しいパスワード（確認）"
                                    value={confirm}
                                    onChange={setConfirm}
                                    visible={showConfirm}
                                    onToggleVisible={() => setShowConfirm((v) => !v)}
                                    autoComplete="new-password"
                                    describedBy={formError ? "reset-password-error" : undefined}
                                    invalid={Boolean(formError)}
                                />

                                {formError && (
                                    <p id="reset-password-error" role="alert" className="text-sm text-[#DC2626]">
                                        {formError}
                                    </p>
                                )}

                                <button
                                    type="submit"
                                    disabled={submitting}
                                    className="w-full h-11 bg-[#14B8A6] hover:bg-[#0D9488] text-white text-sm font-semibold rounded-md transition-colors cursor-pointer disabled:opacity-60 disabled:cursor-not-allowed disabled:hover:bg-[#14B8A6]"
                                >
                                    {submitting ? '更新中...' : 'パスワードを再設定'}
                                </button>
                            </form>
                        </>
                    )}

                    {status === 'success' && (
                        <div role="status">
                            <div className="flex items-center gap-2 mb-2">
                                <CheckCircle2 className="w-5 h-5 text-[#14B8A6] shrink-0" aria-hidden="true" />
                                <h1 className="text-[#0F172A] text-xl font-bold">パスワードを再設定しました</h1>
                            </div>
                            <p className="text-[#475569] text-sm leading-relaxed">
                                新しいパスワードでログインしてください。
                            </p>
                            <Link
                                href="/login"
                                className="mt-8 w-full h-11 flex items-center justify-center bg-[#14B8A6] hover:bg-[#0D9488] text-white text-sm font-semibold rounded-md transition-colors"
                            >
                                トレーナーの方はこちらからログイン
                            </Link>
                            <p className="mt-6 pt-6 border-t border-[#E2E8F0] text-sm text-[#475569] leading-relaxed">
                                Pocket Buddy アプリをご利用の方は、アプリに戻って新しいパスワードでログインしてください
                            </p>
                        </div>
                    )}
                </div>

                {status !== 'success' && (
                    <div className="mt-6 text-center">
                        <Link
                            href="/login"
                            className="text-sm font-medium text-[#14B8A6] hover:text-[#0D9488] transition-colors"
                        >
                            ログイン画面に戻る
                        </Link>
                    </div>
                )}
            </div>
        </main>
    );
}
