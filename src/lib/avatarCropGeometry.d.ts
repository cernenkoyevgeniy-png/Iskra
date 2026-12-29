export const AVATAR_CROP_STAGE: number;

export type AvatarCropOffset = { x: number; y: number };

export type AvatarCropGeometry = {
  displayWidth: number;
  displayHeight: number;
  outputX: number;
  outputY: number;
  outputWidth: number;
  outputHeight: number;
};

export function getAvatarCropGeometry(
  imageWidth: number,
  imageHeight: number,
  zoom?: number,
  offset?: AvatarCropOffset,
  stageSize?: number,
  outputSize?: number,
): AvatarCropGeometry;
