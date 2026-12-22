// Neon Infrastructure as Code (`neon.ts`)
// Project: nori (tiny-block-88122771) · Region: aws-ap-southeast-1
// Declares branch-scoped Neon Object Storage (S3-compatible) bucket for Chat Attachments
// (Excel, Word, PDF, Images & iPhone HEIC — auto-purged after 60 days by nori-api-server).

export default {
  buckets: {
    "nori-chat-files": {
      access: "private",
    },
  },
};
