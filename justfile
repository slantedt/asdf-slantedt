default:
    @bb tasks

# Create the bucket, attach the domain, and prove it serves. Idempotent.
channel-up:
    bb channel-up

channel-status:
    bb channel-status

test:
    bb test
