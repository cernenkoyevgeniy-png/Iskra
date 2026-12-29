import { useEffect, useState } from 'react';
import { useAuth } from '@/lib/authContext';
import { resolveAvatarImageUrl } from '@/lib/avatar';

type Props = {
  url: string | null | undefined;
  name: string;
  size?: 'xs' | 'sm' | 'md' | 'lg' | 'xl';
  className?: string;
  rounded?: 'full' | 'xl' | '2xl';
};

const SIZES: Record<string, string> = {
  xs: 'h-8 w-8 text-sm',
  sm: 'h-9 w-9 text-sm',
  md: 'h-10 w-10 text-base',
  lg: 'h-12 w-12 text-lg',
  xl: 'h-20 w-20 text-2xl',
};

const ROUNDED: Record<string, string> = {
  full: 'rounded-full',
  xl: 'rounded-xl',
  '2xl': 'rounded-2xl',
};

export default function Avatar({ url, name, size = 'md', className = '', rounded = 'full' }: Props) {
  const { user } = useAuth();
  const currentUserId = user?.id ?? null;
  const [imageState, setImageState] = useState<{
    userId: string | null;
    url: string | null;
    failed: boolean;
  }>({ userId: currentUserId, url: null, failed: false });
  const initial = (name?.[0] ?? '?').toUpperCase();

  useEffect(() => {
    let active = true;
    setImageState({ userId: currentUserId, url: null, failed: false });

    if (url) {
      void resolveAvatarImageUrl(url).then((signedUrl) => {
        if (active) setImageState({ userId: currentUserId, url: signedUrl, failed: false });
      });
    }

    return () => {
      active = false;
    };
  }, [url, currentUserId]);

  const wrapperClass = `flex shrink-0 items-center justify-center overflow-hidden bg-gradient-to-br from-spark-500/45 to-spark-300/30 font-display font-bold uppercase text-white ${SIZES[size]} ${ROUNDED[rounded]} ${className}`;

  // Never render an image URL obtained by a different signed-in account,
  // including the render before the account-change effect has run.
  const belongsToCurrentAccount = imageState.userId === currentUserId;
  if (belongsToCurrentAccount && imageState.url && !imageState.failed) {
    return (
      <div className={wrapperClass}>
        <img
          src={imageState.url}
          alt=""
          className="h-full w-full object-cover"
          referrerPolicy="no-referrer"
          onError={() => setImageState((previous) => ({ ...previous, failed: true }))}
        />
      </div>
    );
  }

  return <div className={wrapperClass}>{initial}</div>;
}
