import { Component, type ErrorInfo, type ReactNode } from 'react';
import { reportClientError } from '@/lib/errorTelemetry';

type Props = { children: ReactNode };
type State = { failed: boolean };

export default class AppErrorBoundary extends Component<Props, State> {
  state: State = { failed: false };

  static getDerivedStateFromError(): State {
    return { failed: true };
  }

  componentDidCatch(error: Error, info: ErrorInfo) {
    // Do not upload error text or component stacks: they can contain user data.
    reportClientError('render', error.name || 'Error', 'AppErrorBoundary');
    console.error('Iskra UI rendering error', error.name || 'Error', info.componentStack ? 'component stack captured locally' : '');
  }

  private retry = () => {
    window.location.reload();
  };

  render() {
    if (this.state.failed) {
      return (
        <main className="flex min-h-screen items-center justify-center bg-ink-950 px-5 py-10 text-white">
          <section className="w-full max-w-md rounded-3xl border border-white/10 bg-ink-900 p-7 text-center shadow-2xl">
            <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-2xl bg-rose-500/15 text-rose-200" aria-hidden="true">
              !
            </div>
            <h1 className="mt-4 font-display text-xl font-bold">Что-то пошло не так</h1>
            <p className="mt-2 text-sm leading-6 text-white/60">
              Не удалось отобразить страницу. Обнови приложение. Твои сообщения и профиль не удалены из-за этой ошибки интерфейса.
            </p>
            <button
              type="button"
              onClick={this.retry}
              className="mt-6 inline-flex min-h-11 items-center justify-center rounded-full bg-gradient-to-r from-spark-500 to-rose-500 px-6 py-3 text-sm font-semibold text-white transition-opacity hover:opacity-90 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-300"
            >
              Обновить страницу
            </button>
          </section>
        </main>
      );
    }

    return this.props.children;
  }
}
