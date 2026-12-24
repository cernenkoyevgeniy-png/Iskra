import { useEffect, useState } from 'react';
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

  useEffect(() => {
    let active = true;
    setImageState({ path, userId, url: null, failed: false });
    if (!path || !userId) {
      setImageState({ path, userId, url: null, failed: true });
      return () => { active = false; };
    }

    void resolveMatchMediaUrl(path).then((value) => {
      if (!active) return;
      setImageState({
        path,
        userId,
        url: value,
        failed: !value,
      });
    }).catch(() => {
      if (active) setImageState({ path, userId, url: null, failed: true });
    });

    return () => { active = false; };
  }, [path, userId]);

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
        onError={() => setImageState({ path, userId, url: null, failed: true })}
      />
    </div>
  );
}
