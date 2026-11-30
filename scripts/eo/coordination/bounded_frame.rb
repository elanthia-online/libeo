# frozen_string_literal: true

require 'openssl'
require 'securerandom'

module EO
  module Coordination
    module Transport
      # Proof of the shared token on a bounded exchange, both ways, without the
      # token crossing the wire. The server opens with a challenge; the client
      # answers with its own nonce and a MAC over both and its request; the
      # server's answer carries a MAC over both and the answer. A listener that
      # does not hold the token learns nothing it can use against the real
      # endpoint, and cannot answer with a success the client will accept.
      # @api private
      module Handshake
        # @return [String] a fresh nonce, 32 hex characters
        def self.nonce = SecureRandom.hex(16)

        # @param value [Object]
        # @return [Boolean] whether it has a nonce's form
        def self.nonce?(value) = value.is_a?(String) && value.match?(/\A\h{32}\z/)

        # @param token [String] the shared secret
        # @param role [String] 'request' or 'response', so one cannot stand for the other
        # @param challenge [String] the server's nonce
        # @param nonce [String] the client's nonce
        # @param body [String] the JSON text the MAC covers, as sent
        # @return [String] hex HMAC-SHA256
        def self.mac(token, role, challenge, nonce, body)
          OpenSSL::HMAC.hexdigest('SHA256', token.to_s, [role, challenge, nonce, body].join("\n"))
        end

        # Compare a MAC received with the one expected, in time that does not
        # depend on where they differ.
        #
        # @param given [Object] what the peer sent
        # @param expected [String]
        # @return [Boolean]
        def self.same?(given, expected)
          given.is_a?(String) && given.bytesize == expected.bytesize && OpenSSL.fixed_length_secure_compare(given, expected)
        end
      end

      # Optional newline framing with one monotonic deadline for all socket I/O.
      # Frame limits include the terminating newline. This helper never extends
      # a deadline when a peer supplies another partial chunk.
      # @api private
      module BoundedFrame
        # @return [Integer] default frame limit when only a timeout is supplied
        DEFAULT_MAX_BYTES = 65_536

        # @return [Float] current monotonic time in seconds
        def self.now
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end

        # @param deadline [Numeric] absolute local monotonic deadline
        # @return [Numeric] remaining seconds
        # @raise [IOError] if the deadline has elapsed
        def self.remaining(deadline)
          seconds = deadline - now
          raise IOError, 'transport timeout' unless seconds.positive?

          seconds
        end

        # @param socket [IO] connected nonblocking-capable socket
        # @param deadline [Numeric] absolute local monotonic deadline
        # @param max_bytes [Integer] maximum frame size including newline
        # @return [String] complete frame
        # @raise [IOError] for incomplete, oversized, or timed-out frames
        def self.read(socket, deadline:, max_bytes:)
          buffer = +''.b
          loop do
            raise IOError, 'transport timeout' unless IO.select([socket], nil, nil, remaining(deadline))

            chunk = socket.read_nonblock([4096, max_bytes + 1 - buffer.bytesize].min, exception: false)
            next if chunk == :wait_readable
            raise IOError, 'incomplete frame' unless chunk

            buffer << chunk
            newline = buffer.index("\n")
            size = newline ? newline + 1 : buffer.bytesize
            raise IOError, 'frame too large' if size > max_bytes

            return buffer.byteslice(0, size) if newline
          end
        end

        # @param socket [IO] connected nonblocking-capable socket
        # @param frame [String] complete newline-terminated frame
        # @param deadline [Numeric] absolute local monotonic deadline
        # @param max_bytes [Integer] maximum frame size including newline
        # @return [void]
        # @raise [IOError] for oversized frames or elapsed deadlines
        def self.write(socket, frame, deadline:, max_bytes:)
          raise IOError, 'frame too large' if frame.bytesize > max_bytes

          offset = 0
          while offset < frame.bytesize
            remaining(deadline)
            count = socket.write_nonblock(frame.byteslice(offset, frame.bytesize - offset), exception: false)
            if count == :wait_writable
              raise IOError, 'transport timeout' unless IO.select(nil, [socket], nil, remaining(deadline))
            else
              raise IOError, 'socket write failed' unless count.positive?

              offset += count
            end
          end
        end

        # @param timeout [Numeric] total exchange duration
        # @param max_bytes [Integer] frame cap
        # @return [void]
        # @raise [ArgumentError] unless the supplied bounds are positive and finite
        def self.validate!(timeout, max_bytes)
          unless timeout.is_a?(Numeric) && timeout.real? && timeout.finite? && timeout.positive?
            raise ArgumentError, 'timeout must be positive and finite'
          end
          raise ArgumentError, 'max_frame_bytes must be a positive integer' unless max_bytes.is_a?(Integer) && max_bytes.positive?
        end
      end
    end
  end
end
