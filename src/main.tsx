import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import App from './App.tsx';
import { reportClientError } from './lib/errorTelemetry';
import './index.css';

window.addEventListener('error', (event) => {
  const errorName = event.error instanceof Error ? event.error.name : 'Error';
  reportClientError('runtime', errorName, 'window.error');
});

window.addEventListener('unhandledrejection', (event) => {
  const errorName = event.reason instanceof Error ? event.reason.name : 'UnhandledRejection';
  reportClientError('promise', errorName, 'window.unhandledrejection');
});

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>
);
