SELECT
    job_location,
    count(job_id) AS job_count
FROM
    {{ref('job_postings')}}
GROUP BY job_location
ORDER BY job_count DESC