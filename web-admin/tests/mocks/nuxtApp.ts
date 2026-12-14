export function defineNuxtRouteMiddleware<T extends (...args: never[]) => unknown>(fn: T): T {
  return fn
}

export function navigateTo(
  target: string | { path: string, query?: Record<string, unknown> },
  options?: { replace?: boolean }
) {
  return { target, options }
}

export function definePageMeta(_meta: Record<string, unknown>): void {
  // no-op for unit tests
}

export function useHead(_head: Record<string, unknown>): void {
  // no-op for unit tests
}
