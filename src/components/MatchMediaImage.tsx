import { useEffect, useRef, useState } from 'react';
import { useAuth } from '@/lib/authContext';
import { resolveMatchMediaUrl } from '@/lib/matches';

type Props = {
  path: string | null | undefined;
  alt?: string;
  className?: string;
  imageClassName?: string;
};

type ImageState = {
  path: string | null | undefined;
  userId: string | null;
  url: string | null;
  failed: boolean;
};

type ImageRequest = {
  path: string;
  userId: string;
  active: boolean;
  retried: boolean;
};

export default function MatchMediaImage({
  path,
  alt = '',
  className = '',
  imageClassName = 'h-full w-full object-cover',
}: Props) {
  const { user } = useAuth();
  const userId = user?.id ?? null;
  const [imageState, setImageState] = useState<ImageState>({
    path: null,
    userId: null,
    url: null,
    failed: false,
  });
  const requestRef = useRef<ImageRequest | null>(null);

  useEffect(() => {
    const request: ImageRequest | null = path && userId
      ? { path, userId, active: true, retried: false }
      : null;
    requestRef.current = request;
    setImageState({ path, userId, url: null, failed: false });

    if (!request) {
      setImageState({ path, userId, url: null, failed: true });
      return () => {
        if (requestRef.current === request) requestRef.current = null;
      };
    }

    void resolveMatchMediaUrl(request.path).then((value) => {
      if (!request.active || requestRef.current !== request) return;
      setImageState({
        path: request.path,
        userId: request.userId,
        url: value,
        failed: !value,
      });
    }).catch(() => {
      if (request.active && requestRef.current === request) {
        setImageState({ path: request.path, userId: request.userId, url: null, failed: true });
      }
    });

    return () => {
      request.active = false;
    };
  }, [path, userId]);

  const refreshExpiredUrl = () => {
    const request = requestRef.current;
    if (!request || !request.active || request.path !== path || request.userId !== userId) return;
    if (request.retried) {
      setImageState({ path: request.path, userId: request.userId, url: null, failed: true });
      return;
    }

    request.retried = true;
    setImageState({ path: request.path, userId: request.userId, url: null, failed: false });
    void resolveMatchMediaUrl(request.path, { forceRefresh: true }).then((value) => {
      if (!request.active || requestRef.current !== request) return;
      setImageState({
        path: request.path,
        userId: request.userId,
        url: value,
        failed: !value,
      });
    }).catch(() => {
      if (request.active && requestRef.current === request) {
        setImageState({ path: request.path, userId: request.userId, url: null, failed: true });
      }
    });
  };

  if (!path) return null;

  // Never render a signed URL obtained for a previous path or auth session,
  // even during the render before the effect for a changed user has run.
  const belongsToCurrentRequest =
    imageState.path === path && imageState.userId === userId;
  if (!belongsToCurrentRequest || (!imageState.url && !imageState.failed)) {
    return <div className={'animate-pulse bg-white/[0.04] ' + className} aria-label="Загрузка фото" />;
  }
  if (imageState.failed || !imageState.url) return null;

  return (
    <div className={'overflow-hidden ' + className}>
      <img
        src={imageState.url}
        alt={alt}
        loading="lazy"
        referrerPolicy="no-referrer"
        className={imageClassName}
        onError={refreshExpiredUrl}
      />
    </div>
  );
}
