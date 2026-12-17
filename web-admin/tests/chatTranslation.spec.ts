import { describe, expect, it } from 'vitest'
import {
  detectChatSourceLang,
  isPlaceholderTranslation,
  stripPlaceholderTranslation
} from '../src/lib/chatTranslation'

describe('Chat Translation Language Detection & Legacy Placeholder Stripping', () => {
  it('detects English, Japanese, and Vietnamese accurately regardless of UI fallback language', () => {
    expect(detectChatSourceLang('What is your name ?', 'vi')).toBe('en')
    expect(detectChatSourceLang('What is this ?', 'vi')).toBe('en')
    expect(detectChatSourceLang('今どこにいますか？', 'vi')).toBe('ja')
    expect(detectChatSourceLang('Đường đang kẹt xe nhẹ, em đến trễ khoảng 5 phút ạ.', 'en')).toBe('vi')
    expect(detectChatSourceLang('vang em dang cho o sanh nhe anh', 'en')).toBe('vi')
  })

  it('identifies and strips legacy fake placeholder prefixes cleanly', () => {
    expect(isPlaceholderTranslation('[Dịch tự động EN→VI] What is your name ?')).toBe(true)
    expect(isPlaceholderTranslation('【自動翻訳 VI→JA】Xin chào')).toBe(true)
    expect(isPlaceholderTranslation('[Auto JA→EN] こんにちは')).toBe(true)
    expect(isPlaceholderTranslation('Tên bạn là gì?')).toBe(false)

    expect(stripPlaceholderTranslation('[Dịch tự động EN→VI] What is your name ?')).toBe('What is your name ?')
    expect(stripPlaceholderTranslation('【自動翻訳 VI→JA】Xin chào')).toBe('Xin chào')
  })
})
