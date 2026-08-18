#!/usr/bin/env bb
;; The distribution channel: an R2 bucket, and a custom domain in front of it.
;;
;; Idempotent by construction — every subcommand reads before it writes, and
;; says "already" rather than failing when the answer is already right. This is
;; run rarely and by hand, so the thing that matters is that a second run is
;; harmless.
;;
;; Auth comes from the wrangler OAuth session on this machine. No token is
;; needed here; the CI token in the spec-tools repo is a different, narrower
;; credential (see that repo's `bb deploy-secrets`).
;;
;; "Absent" and "could not tell" are different answers. Every read below
;; checks its command's exit code before drawing a conclusion from its
;; output — a non-zero exit aborts with the underlying stderr shown, rather
;; than being read as "the bucket/domain doesn't exist". A bootstrap recipe
;; that reports "missing" when the real problem is an expired login is worse
;; than one that never ran.

(require '[babashka.fs :as fs]
         '[babashka.process :refer [shell]]
         '[cheshire.core :as json]
         '[clojure.string :as str])

(def bucket "slantedt-tools-dist")
(def domain "tools.slantedt.com")
(def zone "slantedt.com")
(def zone-id-cache ".cf-zone-id")

(defn wrangler [& args]
  (apply shell {:out :string :err :string :continue true :extra-env {"CI" "1"}}
         "npx" "--yes" "wrangler@4" args))

(defn zone-id
  "The Cloudflare zone id for slantedt.com, cached in a gitignored file.
   Resolving it needs an API token; the cache means that is a one-off rather
   than a prerequisite of every run."
  []
  (or (when (fs/exists? zone-id-cache) (str/trim (slurp zone-id-cache)))
      (let [token (System/getenv "CLOUDFLARE_API_TOKEN")]
        (when-not token
          (println "Set CLOUDFLARE_API_TOKEN (Zone:Read is enough) once, so the")
          (println "zone id can be resolved and cached in" zone-id-cache)
          (System/exit 2))
        ;; Parsed, not regexed: the response carries an id for the zone AND one
        ;; for the account, and a regex would take whichever came first.
        (let [r (shell {:out :string :err :string :continue true}
                       "curl" "-fsS" "-H" (str "Authorization: Bearer " token)
                       (str "https://api.cloudflare.com/client/v4/zones?name=" zone))]
          ;; curl -f fails (and emits no body) on a non-2xx response — exactly
          ;; what an invalid or expired token produces. Check that before
          ;; parsing: otherwise cheshire throws an unhandled stack trace on
          ;; empty stdout instead of reaching a readable message.
          (when-not (zero? (:exit r))
            (println "could not reach the Cloudflare API to resolve the zone id.")
            (println "curl exit" (:exit r) "-" (str/trim (:err r)))
            (System/exit 1))
          (let [id (try
                     (-> (json/parse-string (:out r) true) :result first :id)
                     (catch Exception e
                       (println "zone lookup returned output that wasn't the JSON expected:")
                       (println (.getMessage e))
                       (System/exit 1)))]
            (when-not id
              (println "could not resolve the zone id for" zone)
              (System/exit 1))
            (spit zone-id-cache id)
            id)))))

(defn- field-values
  "Values of a `field:` key across wrangler's plain key/value list output,
   e.g. pulling every `name:` value out of `r2 bucket list`. Neither
   `r2 bucket list` nor `r2 bucket domain list` has a --json mode in this
   wrangler version (checked via --help), so existence is decided by
   matching a whole parsed field value, not by scanning raw text for a
   substring — a substring match on 'tools.slantedt.com' would also fire on
   'dev.tools.slantedt.com', and on 'slantedt-tools-dist' would also fire on
   'slantedt-tools-dist-old'."
  [field text]
  (keep (fn [line]
          (let [[k v] (str/split line #":" 2)]
            (when (and v (= (str/trim k) field))
              (str/trim v))))
        (str/split-lines text)))

(defn- list!
  "Runs a wrangler list subcommand and aborts with its stderr if it failed,
   rather than letting a non-zero exit be read downstream as an empty (and
   therefore 'absent') result."
  [args label]
  (let [r (apply wrangler args)]
    (when-not (zero? (:exit r))
      (println "could not" label "- wrangler said:")
      (println (str/trim (str (:out r) (:err r))))
      (System/exit (:exit r)))
    (:out r)))

(defn bucket-exists? []
  (let [out (list! ["r2" "bucket" "list"] "list R2 buckets")]
    (boolean (some #(= bucket %) (field-values "name" out)))))

(defn domain-attached? []
  (let [out (list! ["r2" "bucket" "domain" "list" bucket]
                    (str "list custom domains for " bucket))]
    (boolean (some #(= domain %) (field-values "domain" out)))))

(defn create []
  (if (bucket-exists?)
    (println "bucket" bucket "already exists")
    (let [r (wrangler "r2" "bucket" "create" bucket)]
      (println (:out r) (:err r))
      (when-not (zero? (:exit r)) (System/exit (:exit r))))))

(defn attach []
  (if (domain-attached?)
    (println "domain" domain "already attached to" bucket)
    (let [r (wrangler "r2" "bucket" "domain" "add" bucket
                      "--domain" domain "--zone-id" (zone-id) "-y")]
      (println (:out r) (:err r))
      (when-not (zero? (:exit r)) (System/exit (:exit r))))))

(defn probe
  "Put a known object and read it back over the public domain. Until this
   passes, nothing else in the channel can be trusted — and the failure it
   catches (DNS attached, bucket empty, or domain not yet propagated) is
   invisible from the wrangler side alone."
  []
  (let [body (str "spec-tools distribution channel\n")
        tmp (str (fs/create-temp-file))]
    (spit tmp body)
    (let [put-r (wrangler "r2" "object" "put" (str bucket "/_probe.txt")
                          "--file" tmp "--content-type" "text/plain"
                          "--cache-control" "public, max-age=60" "--remote")]
      ;; Checked before the curl-back: an upload failure must not fall
      ;; through to "probe FAILED" with the misleading "give it a minute"
      ;; hint, when the real cause is right here in wrangler's stderr.
      (when-not (zero? (:exit put-r))
        (println "probe upload FAILED. wrangler said:")
        (println (str/trim (str (:out put-r) (:err put-r))))
        (System/exit (:exit put-r))))
    (let [r (shell {:out :string :continue true} "curl" "-fsS" (str "https://" domain "/_probe.txt"))]
      (if (= body (:out r))
        (println "probe ok:" (str "https://" domain "/_probe.txt"))
        (do (println "probe FAILED. curl said:" (pr-str (:out r)) "exit" (:exit r))
            (println "A freshly attached domain can take a minute; try again before digging.")
            (System/exit 1))))))

(defn status []
  (println "bucket" bucket (if (bucket-exists?) "✓" "missing"))
  (println "domain" domain (if (domain-attached?) "✓" "missing")))

(case (first *command-line-args*)
  "create" (create)
  "attach" (attach)
  "probe" (probe)
  "status" (status)
  "up" (do (create) (attach) (probe))
  (do (println "usage: channel.bb <create|attach|probe|status|up>") (System/exit 2)))
